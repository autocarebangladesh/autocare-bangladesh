-- AutoCare Bangladesh: classified advertisement photo support
-- Additive migration. Existing classified ads and functions remain intact.

CREATE POLICY "Marketplace users upload own classified images"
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
      AND p.role IN ('customer', 'seller', 'garage')
      AND p.archived_at IS NULL
  )
);

CREATE OR REPLACE FUNCTION public.acb_create_classified_ad_v2(
  p_name text,
  p_category text,
  p_price numeric,
  p_condition text,
  p_district text,
  p_phone text,
  p_description text,
  p_listing_type text DEFAULT 'পণ্য',
  p_image_url text DEFAULT ''
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = v_uid
      AND role IN ('customer', 'seller', 'garage')
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer, Seller or Garage account required';
  END IF;

  IF coalesce(trim(p_name), '') = ''
     OR coalesce(trim(p_category), '') = ''
     OR p_price IS NULL OR p_price < 0
     OR coalesce(trim(p_district), '') = ''
     OR coalesce(trim(p_phone), '') = ''
     OR coalesce(trim(p_description), '') = '' THEN
    RAISE EXCEPTION 'সব তথ্য পূরণ করুন';
  END IF;

  IF p_listing_type NOT IN ('পণ্য', 'সেবা', 'গাড়ি/বাইক') THEN
    RAISE EXCEPTION 'Invalid listing type';
  END IF;

  INSERT INTO public.acb_products (
    seller_user_id, name, category, price, stock, active, image_url,
    description, condition_label, district, contact_phone, listing_type
  )
  VALUES (
    v_uid, trim(p_name), trim(p_category), p_price, 1, false,
    coalesce(nullif(trim(p_image_url), ''), ''),
    trim(p_description), coalesce(nullif(trim(p_condition), ''), 'নতুন'),
    trim(p_district), trim(p_phone), p_listing_type
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_create_classified_ad_v2(text,text,numeric,text,text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acb_create_classified_ad_v2(text,text,numeric,text,text,text,text,text,text) TO authenticated;
