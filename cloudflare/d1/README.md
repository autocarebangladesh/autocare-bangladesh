# D1 prototype (Stage 2)

This folder contains an isolated Cloudflare D1 schema for the first AutoCare vertical slice:
1. Public product catalogue read.
2. Guest order storage.
3. Worker-side rate-limit counters.

Apply only to a newly created test D1 database. Do not apply to Supabase and do not connect it to production.

## Apply later from Wrangler

After creating a separate D1 database in the owner's Cloudflare account and configuring its binding in a Worker, apply:

```sh
npx wrangler d1 execute autocare-bangladesh-test --remote --file=cloudflare/d1/0001_prototype.sql
```

The database name above is a suggested test name; use the exact name actually created in Cloudflare.

## Important

- No live customer, seller, garage, or order data is included.
- Do not expose tracking tokens or raw IP addresses in logs.
- Guest order creation must validate product availability and prices on the server, calculate totals on the server, use cryptographically random IDs/tokens, hash tracking tokens before storage, and enforce rate limits.
- Do not trust client-submitted unit prices or totals.
- This schema is not yet connected to the website and is not production-ready.
- Supabase remains the active backend until all required API, Auth, authorization, image storage, backup, and acceptance tests pass.

## Load synthetic catalogue fixtures

After applying `0001_prototype.sql` to the isolated test database, load fictional test products:

```sh
npx wrangler d1 execute <YOUR_TEST_DATABASE_NAME> --remote --file=cloudflare/d1/0002_seed_test_products.sql
```

The seed contains:
- Two active, in-stock fictional products in different categories.
- One active but out-of-stock fictional product.
- One archived fictional product, which must not appear in the public API.
- No real seller account, customer phone, image, order, or payment data.

Expected catalogue checks after deployment and binding:
- `GET /api/products` returns the three active rows, excluding the archived row.
- `GET /api/products?category=ইঞ্জিন%20অয়েল` returns only the synthetic engine-oil row.
- `GET /api/products?limit=1` returns at most one row.
- `GET /api/products?q=Archived` returns an empty list.
- The out-of-stock row remains visible with `stock: 0`; the UI may filter it separately.

Do not run these commands against a production database.
