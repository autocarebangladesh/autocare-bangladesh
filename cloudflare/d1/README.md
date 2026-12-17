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
