# AutoCare Bangladesh — Cloudflare Stage 1 and Database Inventory

Checked: 2026-12-17
Branch: cloudflare-test
Scope: assessment only; no live data copied and no production system changed.

## Stage 1 — Cloudflare Pages preview settings

The repository root contains the static site entry point and static assets:
- `index.html`
- `admin.html`
- `staff.html`
- `manifest.json`
- `sw.js`
- `icon.svg`
- `vehicle-catalog.js`

For the Pages Git integration preview project:
- Framework preset: None
- Build command: leave empty
- Build output directory: `.` (repository root)
- Root directory: leave empty
- Environment variables: leave empty for this static preview
- Configure the Pages production branch as `cloudflare-test` for this separate test project.
- Keep preview deployments enabled if available.
- Do not connect a custom production domain or change DNS during this test.

The static preview does not migrate the database. The current frontend still calls Supabase, so database-backed features require the existing Supabase project to remain available during Stage 1.

## Database inventory — read-only Supabase metadata inspection

The public schema currently lists 26 tables. All listed tables have RLS enabled.

### AutoCare tables in scope (22)
- `profiles`
- `sellers`
- `products`
- `orders`
- `order_items`
- `garages`
- `garage_bookings`
- `commission_settings`
- `staff_permissions`
- `acb_garage_applications`
- `acb_products`
- `acb_orders`
- `acb_payments`
- `acb_delivery_jobs`
- `acb_commission_rules`
- `acb_staff_permissions`
- `acb_order_items`
- `acb_order_commissions`
- `acb_garage_bookings`
- `acb_app_settings`
- `acb_garage_finance_entries`
- `site_assets`

### Explicitly out of scope
- `rbd_profiles`
- `rbd_vehicles`
- `rbd_rides`

These Ride BD tables are in the same Supabase project but must never be copied, modified, or deleted as part of AutoCare migration.

### Unrelated table
- `test` — an empty test table; exclude unless the owner later confirms it belongs to AutoCare.

## Migration implications

- The frontend currently uses Supabase JS, Supabase Auth, Postgres RPC functions, an Edge Function named `acb-guest-commerce`, and the Supabase Storage bucket `site-assets`.
- D1 uses SQLite, so PostgreSQL schema/data cannot be copied directly.
- Before creating a production-like D1 schema, inspect all columns, constraints, indexes, RPC dependencies, and data ownership. Replace Supabase Auth only with a separately reviewed secure identity/session design.
- Never copy Supabase service-role credentials into browser code or this repository.
- Start D1 development with synthetic data. Migrate real AutoCare records only after backup/export and owner approval.

## Current status

- GitHub branch only: documentation change.
- No Cloudflare Pages deployment has been confirmed.
- No D1 database or Worker has been created.
- No Supabase data, schema, Auth, Storage, DNS, or Vercel production settings have been changed.
