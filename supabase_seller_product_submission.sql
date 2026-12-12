-- AutoCare Bangladesh: seller product submission with optional product photo
-- Additive migration: does not delete or overwrite existing product records.

CREATE POLICY "Approved sellers upload product images"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'product-images'
  AND (storage.foldername(name))[1] = auth.uid()::text
  AND EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  )
);

CREATE OR REPLACE FUNCTION public.seller_submit_product(
  p_name text,
  p_category text,
  p_price numeric,
  p_stock integer,
  p_description text,
  p_district text,
  p_phone text,
  p_image_url text DEFAULT ''
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_product_id uuid;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = v_uid
      AND role = 'seller'
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF coalesce(trim(p_name), '') = ''
     OR coalesce(trim(p_category), '') = ''
     OR p_price IS NULL OR p_price <= 0
     OR p_stock IS NULL OR p_stock < 0
     OR coalesce(trim(p_description), '') = ''
     OR coalesce(trim(p_district), '') = ''
     OR coalesce(trim(p_phone), '') = '' THEN
    RAISE EXCEPTION 'সব তথ্য সঠিকভাবে পূরণ করুন';
  END IF;

  INSERT INTO public.acb_products (
    seller_user_id, name, category, price, stock, active,
    image_url, description, condition_label, district,
    contact_phone, listing_type
  )
  VALUES (
    v_uid, trim(p_name), trim(p_category), p_price, p_stock, false,
    coalesce(nullif(trim(p_image_url), ''), ''), trim(p_description),
    'নতুন', trim(p_district), trim(p_phone), 'পণ্য'
  )
  RETURNING id INTO v_product_id;

  RETURN v_product_id;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_submit_product(text,text,numeric,integer,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_submit_product(text,text,numeric,integer,text,text,text,text) TO authenticated;
