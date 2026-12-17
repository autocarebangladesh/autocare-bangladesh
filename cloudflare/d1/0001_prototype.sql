-- AutoCare Cloudflare D1 prototype schema
-- Synthetic/test data only. Does not import or alter Supabase records.
-- This is an isolated Stage 2 prototype, not production-ready authentication.

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS catalog_products (
  id TEXT PRIMARY KEY,
  seller_user_id TEXT,
  name TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT '',
  price REAL NOT NULL DEFAULT 0 CHECK (price >= 0),
  stock INTEGER NOT NULL DEFAULT 0 CHECK (stock >= 0),
  active INTEGER NOT NULL DEFAULT 0 CHECK (active IN (0, 1)),
  image_url TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  condition_label TEXT NOT NULL DEFAULT 'নতুন',
  district TEXT NOT NULL DEFAULT '',
  contact_phone TEXT NOT NULL DEFAULT '',
  listing_type TEXT NOT NULL DEFAULT 'পণ্য',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  archived_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_catalog_products_active_category
  ON catalog_products(active, category, archived_at);

CREATE INDEX IF NOT EXISTS idx_catalog_products_created
  ON catalog_products(created_at DESC);

CREATE TABLE IF NOT EXISTS guest_orders (
  id TEXT PRIMARY KEY,
  customer_name TEXT NOT NULL,
  customer_phone TEXT NOT NULL,
  delivery_address TEXT NOT NULL,
  customer_note TEXT NOT NULL DEFAULT '',
  total_amount REAL NOT NULL CHECK (total_amount >= 0),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','confirmed','processing','shipped','delivered','cancelled')),
  tracking_token_hash TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE INDEX IF NOT EXISTS idx_guest_orders_phone_created
  ON guest_orders(customer_phone, created_at DESC);

CREATE TABLE IF NOT EXISTS guest_order_items (
  id TEXT PRIMARY KEY,
  order_id TEXT NOT NULL REFERENCES guest_orders(id) ON DELETE CASCADE,
  product_id TEXT REFERENCES catalog_products(id),
  product_name TEXT NOT NULL,
  unit_price REAL NOT NULL CHECK (unit_price >= 0),
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  line_total REAL NOT NULL CHECK (line_total >= 0)
);

CREATE INDEX IF NOT EXISTS idx_guest_order_items_order
  ON guest_order_items(order_id);

-- Worker-side throttling. Store only a hashed client key, never raw IP/phone.
CREATE TABLE IF NOT EXISTS api_rate_limits (
  key_hash TEXT NOT NULL,
  window_start INTEGER NOT NULL,
  request_count INTEGER NOT NULL DEFAULT 0 CHECK (request_count >= 0),
  PRIMARY KEY (key_hash, window_start)
);
