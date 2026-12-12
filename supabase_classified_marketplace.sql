-- AutoCare Bangladesh: Bikroy-style classified marketplace foundation
-- Adds listing details without deleting existing products or user data.

ALTER TABLE public.acb_products
  ADD COLUMN IF NOT EXISTS description text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS condition_label text NOT NULL DEFAULT 'নতুন',
  ADD COLUMN IF NOT EXISTS district text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS contact_phone text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS listing_type text NOT NULL DEFAULT 'পণ্য';

-- A logged-in Customer, Seller or Garage may submit an advertisement.
-- New advertisements stay inactive until Super Admin approval.
CREATE OR REPLACE FUNCTION public.acb_create_classified_ad(
  p_name text,
  p_category text,
  p_price numeric,
  p_condition text,
  p_district text,
  p_phone text,
  p_description text,
  p_listing_type text DEFAULT 'পণ্য'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Login required'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id=v_uid AND role IN ('customer','seller','garage')
      AND archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Active Customer, Seller or Garage account required'; END IF;

  IF coalesce(trim(p_name),'')='' OR coalesce(trim(p_category),'')=''
     OR p_price IS NULL OR p_price<0 OR coalesce(trim(p_district),'')=''
     OR coalesce(trim(p_phone),'')='' OR coalesce(trim(p_description),'')='' THEN
    RAISE EXCEPTION 'সব তথ্য পূরণ করুন';
  END IF;
  IF p_listing_type NOT IN ('পণ্য','সেবা','গাড়ি/বাইক') THEN
    RAISE EXCEPTION 'Invalid listing type';
  END IF;

  INSERT INTO public.acb_products
    (seller_user_id,name,category,price,stock,active,description,condition_label,district,contact_phone,listing_type)
  VALUES
    (v_uid,trim(p_name),trim(p_category),p_price,1,false,trim(p_description),
     coalesce(nullif(trim(p_condition),''),'নতুন'),trim(p_district),trim(p_phone),p_listing_type)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.public_list_classified_ads()
RETURNS TABLE (
  id uuid, name text, category text, price numeric, image_url text,
  description text, condition_label text, district text,
  contact_phone text, listing_type text, created_at timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$$
  SELECT p.id,p.name,p.category,p.price,p.image_url,p.description,
         p.condition_label,p.district,p.contact_phone,p.listing_type,p.created_at
  FROM public.acb_products p
  WHERE p.active=true AND p.archived_at IS NULL
  ORDER BY p.created_at DESC
  LIMIT 100;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_classified_ads()
RETURNS SETOF public.acb_products
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY SELECT p.* FROM public.acb_products p
    WHERE p.active=false AND p.archived_at IS NULL AND p.contact_phone <> ''
    ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_classified_status(p_id uuid,p_active boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$$
BEGIN
  PERFORM public.acb_require_super_admin();
  UPDATE public.acb_products SET active=p_active WHERE id=p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Advertisement not found'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_create_classified_ad(text,text,numeric,text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.public_list_classified_ads() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_set_classified_status(uuid,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_classified_ads() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acb_create_classified_ad(text,text,numeric,text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.public_list_classified_ads() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_classified_status(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_classified_ads() TO authenticated;
