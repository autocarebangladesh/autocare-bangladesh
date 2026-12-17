// Cloudflare Pages Function: POST /api/guest-orders
// TEST-ONLY guest order intake. Uses D1 catalogue prices; never trusts client totals.
// Inventory is checked at creation time but NOT reserved or decremented. Admin must
// recheck stock before confirming an order. Do not use for production until audited.

const json = (body, status = 200) =>
  Response.json(body, {
    status,
    headers: { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" }
  });

async function sha256(value) {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
}

function randomHex(byteCount) {
  const bytes = crypto.getRandomValues(new Uint8Array(byteCount));
  return Array.from(bytes, b => b.toString(16).padStart(2, "0")).join("");
}

export async function onRequestPost({ request, env }) {
  if (!env || !env.DB) return json({ ok: false, error: "test_database_not_configured" }, 503);

  let input;
  try {
    input = await request.json();
  } catch {
    return json({ ok: false, error: "invalid_json" }, 400);
  }

  const customerName = typeof input.customerName === "string" ? input.customerName.trim() : "";
  const customerPhone = typeof input.customerPhone === "string" ? input.customerPhone.trim() : "";
  const deliveryAddress = typeof input.deliveryAddress === "string" ? input.deliveryAddress.trim() : "";
  const customerNote = typeof input.customerNote === "string" ? input.customerNote.trim() : "";
  const productId = typeof input.productId === "string" ? input.productId.trim() : "";
  const quantity = Number(input.quantity);

  if (!customerName || customerName.length > 100 ||
      !/^\\+?[0-9\\- ]{8,20}$/.test(customerPhone) ||
      !deliveryAddress || deliveryAddress.length > 500 ||
      customerNote.length > 500 ||
      !productId || productId.length > 100 ||
      !Number.isSafeInteger(quantity) || quantity < 1 || quantity > 20) {
    return json({ ok: false, error: "invalid_order_details" }, 400);
  }

  try {
    // Hash the platform-provided client address before storing any rate-limit key.
    const clientAddress = request.headers.get("CF-Connecting-IP") || "unknown";
    const rateKey = await sha256("acb-test-guest-order:" + clientAddress);
    const windowStart = Math.floor(Date.now() / 60000);
    await env.DB.prepare(`
      INSERT INTO api_rate_limits (key_hash, window_start, request_count)
      VALUES (?, ?, 1)
      ON CONFLICT(key_hash, window_start)
      DO UPDATE SET request_count = request_count + 1
    `).bind(rateKey, windowStart).run();

    const rate = await env.DB.prepare(
      "SELECT request_count FROM api_rate_limits WHERE key_hash = ? AND window_start = ?"
    ).bind(rateKey, windowStart).first();
    if (!rate || rate.request_count > 5) {
      return json({ ok: false, error: "rate_limit_exceeded" }, 429);
    }

    const product = await env.DB.prepare(`
      SELECT id, name, price, stock
      FROM catalog_products
      WHERE id = ? AND active = 1 AND archived_at IS NULL
    `).bind(productId).first();

    if (!product) return json({ ok: false, error: "product_not_available" }, 404);
    if (!Number.isFinite(Number(product.price)) || Number(product.price) < 0 ||
        !Number.isInteger(Number(product.stock)) || Number(product.stock) < quantity) {
      return json({ ok: false, error: "insufficient_stock" }, 409);
    }

    const orderId = randomHex(16);
    const trackingToken = randomHex(24);
    const trackingTokenHash = await sha256(trackingToken);

    // Re-read the product price inside INSERT...SELECT. Client-submitted prices are ignored.
    // D1 batch is atomic. Stock is not reserved; stock must be checked again at confirmation.
    const results = await env.DB.batch([
      env.DB.prepare(`
        INSERT INTO guest_orders (
          id, customer_name, customer_phone, delivery_address, customer_note,
          total_amount, status, tracking_token_hash
        )
        SELECT ?, ?, ?, ?, ?, p.price * ?, 'pending', ?
        FROM catalog_products p
        WHERE p.id = ? AND p.active = 1 AND p.archived_at IS NULL
          AND p.stock >= ? AND p.price >= 0
      `).bind(
        orderId, customerName, customerPhone, deliveryAddress, customerNote,
        quantity, trackingTokenHash, productId, quantity
      ),
      env.DB.prepare(`
        INSERT INTO guest_order_items (
          id, order_id, product_id, product_name, unit_price, quantity, line_total
        )
        SELECT ?, o.id, p.id, p.name, p.price, ?, p.price * ?
        FROM guest_orders o
        JOIN catalog_products p ON p.id = ?
        WHERE o.id = ? AND p.active = 1 AND p.archived_at IS NULL
      `).bind(randomHex(16), quantity, quantity, productId, orderId)
    ]);

    if (!results[0] || results[0].meta?.changes !== 1 ||
        !results[1] || results[1].meta?.changes !== 1) {
      return json({ ok: false, error: "product_stock_changed_retry" }, 409);
    }

    const order = await env.DB.prepare(`
      SELECT id, total_amount, status, created_at
      FROM guest_orders WHERE id = ?
    `).bind(orderId).first();

    return json({
      ok: true,
      order,
      trackingToken,
      message: "Order request received. Stock will be rechecked before confirmation."
    }, 201);
  } catch {
    return json({ ok: false, error: "order_service_unavailable" }, 503);
  }
}
