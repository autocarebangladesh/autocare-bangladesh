-- AutoCare Bangladesh: ensure classified listing columns exist.
-- Safe migration: adds missing columns only; existing data is preserved.

ALTER TABLE public.acb_products
  ADD COLUMN IF NOT EXISTS description text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS condition_label text NOT NULL DEFAULT 'নতুন',
  ADD COLUMN IF NOT EXISTS district text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS contact_phone text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS listing_type text NOT NULL DEFAULT 'পণ্য',
  ADD COLUMN IF NOT EXISTS image_url text NOT NULL DEFAULT '';
