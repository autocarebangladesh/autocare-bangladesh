# AutoCare Cloudflare Stage 2 — Read-only API test

Branch: `cloudflare-test`  
Status: code prepared; not deployed and not connected to any database.

## Included Pages Functions

- `GET /api/health` — checks whether the test D1 binding exists and can run `SELECT 1`.
- `GET /api/products` — reads active, non-archived rows from the isolated `catalog_products` table.
  - Optional query parameters: `q`, `category`, `limit` (1–50).
  - Uses bound SQL parameters; does not accept client-provided SQL.
  - Returns no seller private fields or account credentials.

## Cloudflare Pages configuration required

1. Keep this as a separate test Pages project.
2. Set its production branch to `cloudflare-test`.
3. Build command: empty.
4. Build output directory: `.` (repository root).
5. Root directory: empty.
6. After creating a dedicated test D1 database, add a Pages Function binding named `DB` pointing only to that test database.
7. Apply `cloudflare/d1/0001_prototype.sql` to that test database before testing `/api/products`.

## Safe test URLs after deployment

- `/api/health`
- `/api/products`

Expected before D1 is connected: HTTP 503 with a generic `test_database_not_configured` response from the catalogue endpoint.  
Expected after D1 is connected: health returns `database: connected`; catalogue returns an empty list until synthetic products are inserted.

## Explicit exclusions

- No production Supabase connection or credentials.
- No customer, seller, garage, payment, or order data.
- No changes to `main`, Vercel, DNS, Supabase, or Ride BD tables.
- These endpoints are a test-only read-only slice, not production-ready commerce or authentication.
