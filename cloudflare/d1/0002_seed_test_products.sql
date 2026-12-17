-- AutoCare Cloudflare D1 synthetic catalogue fixtures
-- TEST ONLY: these are fictional products and contact details.
-- Apply only to the isolated Cloudflare test D1 database after 0001_prototype.sql.

INSERT OR REPLACE INTO catalog_products (
  id, seller_user_id, name, category, price, stock, active, image_url,
  description, condition_label, district, contact_phone, listing_type,
  created_at, archived_at
) VALUES
(
  'test-product-engine-oil-001', NULL, 'Synthetic Engine Oil 20W-50 (Test)',
  'ইঞ্জিন অয়েল', 1250, 20, 1, '',
  'Cloudflare D1 catalogue test item only. Not a real product listing.',
  'নতুন', 'ঢাকা', '', 'পণ্য',
  '2026-01-01T10:00:00.000Z', NULL
),
(
  'test-product-bike-chain-001', NULL, 'Synthetic Bike Chain (Test)',
  'বাইক পার্টস', 850, 12, 1, '',
  'Cloudflare D1 catalogue test item only. Not a real product listing.',
  'নতুন', 'চট্টগ্রাম', '', 'পণ্য',
  '2026-01-02T10:00:00.000Z', NULL
),
(
  'test-product-car-filter-001', NULL, 'Synthetic Car Air Filter (Test)',
  'কার পার্টস', 1450, 0, 1, '',
  'Cloudflare D1 catalogue test item only. Out-of-stock filter test.',
  'নতুন', 'গাজীপুর', '', 'পণ্য',
  '2026-01-03T10:00:00.000Z', NULL
),
(
  'test-product-archived-001', NULL, 'Synthetic Archived Item (Test)',
  'অন্যান্য', 300, 5, 1, '',
  'Must not appear in the public catalogue because it is archived.',
  'ব্যবহৃত', 'ঢাকা', '', 'পণ্য',
  '2026-01-04T10:00:00.000Z', '2026-01-05T10:00:00.000Z'
);
