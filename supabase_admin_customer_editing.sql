-- AutoCare Bangladesh: editable Customer contact profile for Super Admin.
-- Existing accounts and authentication credentials are preserved.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS full_name text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS phone text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS district text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS address text NOT NULL DEFAULT '';

CREATE OR REPLACE FUNCTION public.admin_list_customer_profiles()
RETURNS TABLE(
  customer_id uuid,
  full_name text,
  phone text,
  district text,
  address text,
  archived_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY
    SELECT p.id,p.full_name,p.phone,p.district,p.address,p.archived_at
    FROM public.profiles p
    WHERE p.role='customer'
    ORDER BY p.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_customer_profile(
  p_customer_id uuid,
  p_full_name text,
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
  IF p_customer_id IS NULL
     OR coalesce(trim(p_full_name),'')=''
     OR coalesce(trim(p_phone),'')='' THEN
    RAISE EXCEPTION 'Customer-এর নাম ও মোবাইল নম্বর দিতে হবে';
  END IF;
  UPDATE public.profiles
  SET full_name=trim(p_full_name),phone=trim(p_phone),
      district=coalesce(trim(p_district),''),address=coalesce(trim(p_address),'')
  WHERE id=p_customer_id AND role='customer' AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Active Customer পাওয়া যায়নি'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_customer_profiles() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_customer_profile(uuid,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_customer_profiles() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_customer_profile(uuid,text,text,text,text) TO authenticated;
