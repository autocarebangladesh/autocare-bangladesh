// Cloudflare Pages Function: GET /api/health
// Safe diagnostic endpoint. Does not expose secrets or database contents.
export async function onRequestGet({ env }) {
  const hasDatabaseBinding = Boolean(env && env.DB);
  if (!hasDatabaseBinding) {
    return Response.json(
      { ok: false, service: "autocare-api", database: "not_configured" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    );
  }

  try {
    await env.DB.prepare("SELECT 1 AS ok").first();
    return Response.json(
      { ok: true, service: "autocare-api", database: "connected" },
      { headers: { "Cache-Control": "no-store" } }
    );
  } catch {
    return Response.json(
      { ok: false, service: "autocare-api", database: "unavailable" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    );
  }
}
