-- AutoCare Bangladesh: Super Admin editing for Seller and Garage business profiles.
-- Preserves account roles, approval status, ownership and existing records.

CREATE OR REPLACE FUNCTION public.admin_update_seller_details(
  p_seller_id uuid,
  p_shop_name text,
  p_owner_name text,
  p_phone text,
  p_district text,
  p_address text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_seller_id IS NULL
     OR coalesce(trim(p_shop_name),'')=''
     OR coalesce(trim(p_owner_name),'')=''
     OR coalesce(trim(p_phone),'')=''
     OR coalesce(trim(p_district),'')=''
     OR coalesce(trim(p_address),'')='' THEN
    RAISE EXCEPTION 'সব Seller তথ্য পূরণ করুন';
  END IF;
  UPDATE public.sellers
  SET shop_name=trim(p_shop_name), owner_name=trim(p_owner_name),
      phone=trim(p_phone), district=trim(p_district), address=trim(p_address)
  WHERE id=p_seller_id AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Seller পাওয়া যায়নি অথবা Archive করা আছে'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_garage_details(
  p_garage_id uuid,
  p_garage_name text,
  p_owner_name text,
  p_phone text,
  p_district text,
  p_address text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_garage_id IS NULL
     OR coalesce(trim(p_garage_name),'')=''
     OR coalesce(trim(p_owner_name),'')=''
     OR coalesce(trim(p_phone),'')=''
     OR coalesce(trim(p_district),'')=''
     OR coalesce(trim(p_address),'')='' THEN
    RAISE EXCEPTION 'সব Garage তথ্য পূরণ করুন';
  END IF;
  UPDATE public.acb_garage_applications
  SET garage_name=trim(p_garage_name), owner_name=trim(p_owner_name),
      phone=trim(p_phone), district=trim(p_district), address=trim(p_address)
  WHERE id=p_garage_id AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garage পাওয়া যায়নি অথবা Archive করা আছে'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_seller_details(uuid,text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_garage_details(uuid,text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_seller_details(uuid,text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_garage_details(uuid,text,text,text,text,text) TO authenticated;
