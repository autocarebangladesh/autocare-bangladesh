// Cloudflare Pages Function: GET /api/products
// Read-only public catalogue endpoint for synthetic D1 test data.
// It never falls back to or reads the production Supabase database.
export async function onRequestGet({ request, env }) {
  if (!env || !env.DB) {
    return Response.json(
      { ok: false, error: "test_database_not_configured" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    );
  }

  const url = new URL(request.url);
  const category = (url.searchParams.get("category") || "").trim().slice(0, 80);
  const search = (url.searchParams.get("q") || "").trim().slice(0, 100);
  const requestedLimit = Number.parseInt(url.searchParams.get("limit") || "24", 10);
  const limit = Number.isFinite(requestedLimit)
    ? Math.max(1, Math.min(requestedLimit, 50))
    : 24;

  const clauses = ["active = 1", "archived_at IS NULL"];
  const values = [];

  if (category) {
    clauses.push("category = ?");
    values.push(category);
  }

  if (search) {
    // Escape SQL LIKE wildcards so user input is treated literally.
    const escaped = search.replace(/[\\%_]/g, "\\$&");
    clauses.push("(name LIKE ? ESCAPE '\\\\' OR description LIKE ? ESCAPE '\\\\')");
    values.push("%" + escaped + "%", "%" + escaped + "%");
  }

  values.push(limit);

  try {
    const sql = `
      SELECT id, name, category, price, stock, image_url, description,
             condition_label, district, listing_type, created_at
      FROM catalog_products
      WHERE ${clauses.join(" AND ")}
      ORDER BY created_at DESC
      LIMIT ?
    `;
    const result = await env.DB.prepare(sql).bind(...values).all();
    return Response.json(
      { ok: true, products: result.results || [] },
      {
        headers: {
          "Cache-Control": "public, max-age=30, s-maxage=60",
          "X-Content-Type-Options": "nosniff"
        }
      }
    );
  } catch {
    return Response.json(
      { ok: false, error: "catalogue_unavailable" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    );
  }
}
