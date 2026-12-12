-- AutoCare Bangladesh: Super Admin full product editing
-- Additive and data-preserving. Existing products are never deleted.

CREATE OR REPLACE FUNCTION public.admin_update_marketplace_product(
  p_product_id uuid,
  p_name text,
  p_category text,
  p_price numeric,
  p_stock integer,
  p_description text,
  p_district text,
  p_phone text,
  p_image_url text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_product_id IS NULL
     OR coalesce(trim(p_name), '') = ''
     OR coalesce(trim(p_category), '') = ''
     OR p_price IS NULL OR p_price < 0
     OR p_stock IS NULL OR p_stock < 0 THEN
    RAISE EXCEPTION 'পণ্যের নাম, ক্যাটাগরি, দাম ও স্টক সঠিকভাবে দিন';
  END IF;

  UPDATE public.acb_products
  SET name = trim(p_name),
      category = trim(p_category),
      price = p_price,
      stock = p_stock,
      description = coalesce(trim(p_description), ''),
      district = coalesce(trim(p_district), ''),
      contact_phone = coalesce(trim(p_phone), ''),
      image_url = coalesce(trim(p_image_url), '')
  WHERE id = p_product_id
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'পণ্য পাওয়া যায়নি অথবা Archive করা আছে';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_marketplace_product(uuid,text,text,numeric,integer,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_marketplace_product(uuid,text,text,numeric,integer,text,text,text,text) TO authenticated;
