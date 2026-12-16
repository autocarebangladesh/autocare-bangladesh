# AutoCare Bangladesh — Cloudflare D1 Migration Plan

Status: assessment only. No production DNS, Vercel deployment, Supabase schema, customer data, or authentication has been changed.

## Goal
Evaluate a low-cost alternative in which the static website is hosted on Cloudflare and the application database/API eventually moves from Supabase to Cloudflare D1 + Workers. Keep the current production system working until the replacement passes full acceptance tests.

## Current system inventory (read-only inspection, 2026-12-17)
- Frontend: static HTML/CSS/JavaScript in the repository; currently configured to use Supabase JS.
- Supabase project: AutoCare Bangladesh, project ref `onhxgrhehktthnzjorhs`.
- Public schema includes AutoCare tables such as `profiles`, `sellers`, `garages`, `products`, `orders`, `order_items`, `garage_bookings`, `commission_settings`, `staff_permissions`, `acb_*`, and `site_assets`.
- The same Supabase project also contains Ride BD tables: `rbd_profiles`, `rbd_rides`, `rbd_vehicles`. These are out of scope and must not be migrated, edited, or deleted as part of AutoCare work.
- AutoCare currently uses Supabase Auth and many Postgres RPC functions. The public guest-commerce Edge Function `acb-guest-commerce` calls Postgres RPCs including guest order, booking, tracking, payment, and rate-limit operations.
- Website image management currently uses Supabase Storage bucket `site-assets` and the `site_assets` table.

## Important compatibility finding
Cloudflare D1 is SQLite-based. Cloudflare's official documentation says PostgreSQL/MySQL dumps cannot be imported directly because SQL syntax and data types differ. Therefore this is not a connection-string change or a direct database copy.

The current application also depends on Supabase Auth, Postgres Row Level Security, Postgres RPC functions, and Supabase Storage. Moving to D1 requires replacing those services, not just converting tables:
1. Design a D1 SQLite schema and carefully map types, indexes, foreign keys, constraints, and timestamps.
2. Build Cloudflare Worker API endpoints for public catalog, guest orders/bookings/tracking/payment submissions, seller/garage/admin workflows, commissions, settings, and rate limiting.
3. Replace Supabase Auth with a secure authentication/session system; never move password hashes or sessions without a reviewed migration design.
4. Rebuild role and row-level authorization in Worker code and test every role boundary.
5. Move managed images to Cloudflare R2 or another storage provider and update the admin upload flow.
6. Export/import only AutoCare data after a verified backup; do not include any `rbd_*` tables.
7. Update frontend calls to the new API only after parity tests pass.

## Suggested staged rollout
### Stage 1 — Static hosting preview
- Connect the existing GitHub repository to Cloudflare using the user's own Cloudflare login and GitHub authorization.
- Deploy a preview branch first; keep production branch and current Vercel domain unchanged.
- Confirm the static site loads and all asset paths work. This stage does not move the database.

### Stage 2 — D1/Workers prototype (isolated)
- Create a separate D1 database and Worker in the user's Cloudflare account.
- Implement a small, non-production vertical slice first: public product catalogue read, then guest order creation with rate limiting.
- Use synthetic test records only. No production customer data or credentials.
- Compare returned results with current Supabase behavior.

### Stage 3 — Feature parity and security
- Rebuild all required workflows and test Customer, Seller, Garage, Staff Admin, and Super Admin permissions.
- Test order/payment/booking tracking, stock handling, commissions, image uploads, account persistence, archive/restore, and admin management.
- Add export/backup and restore drills.

### Stage 4 — Controlled cutover
- Only after explicit owner approval, freeze writes briefly, take and verify a fresh backup, migrate AutoCare data, test the new system, then switch the domain.
- Keep the old Supabase/Vercel setup intact during a rollback window. Never delete it as part of the initial cutover.

## Cloudflare free-tier planning limits to monitor
Current Cloudflare docs list Workers Free at 100,000 requests/day; D1 Free at 500 MB per database, 5 GB total storage per account, 5 million rows read/day, and 100,000 rows written/day. D1 Free Time Travel retention is 7 days. Limits and pricing can change; check the dashboard before launch.

## Required owner action
The assistant cannot authorize GitHub access or create resources inside the user's Cloudflare account without the owner completing Cloudflare sign-in and GitHub authorization. Do not share passwords, API tokens, or Supabase service-role keys in chat. Once the preview URL is available, it can be tested before any database migration.

## Safety rules
- Do not modify `main`, Vercel production, domain DNS, or the live Supabase project during prototype work.
- Do not alter any `rbd_*` objects.
- Do not expose service-role or secret keys in frontend code, GitHub, or chat.
- Do not claim migration is complete until all acceptance tests and a restore test pass.
