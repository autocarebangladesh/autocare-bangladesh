-- AutoCare Bangladesh: customer, seller and garage account setup
-- Safe to run in Supabase SQL Editor. Does not drop tables or existing user data.

-- 1) New email registrations receive a customer profile automatically.
CREATE OR REPLACE FUNCTION public.acb_create_customer_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id, role)
  VALUES (NEW.id, 'customer')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DO $trigger$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_auth_user_customer_profile'
      AND tgrelid = 'auth.users'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_auth_user_customer_profile
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION public.acb_create_customer_profile();
  END IF;
END;
$trigger$;

-- 2) Backfill profiles for existing Auth users only when no profile exists.
-- Existing roles, including super_admin, are never overwritten.
INSERT INTO public.profiles (id, role)
SELECT u.id, 'customer'
FROM auth.users AS u
LEFT JOIN public.profiles AS p ON p.id = u.id
WHERE p.id IS NULL
ON CONFLICT (id) DO NOTHING;

-- 3) Remove the obsolete seller RPC signature if it exists.
-- The website now calls acb_submit_seller_application_v2 instead.
-- No CASCADE is used, so PostgreSQL will protect any dependent objects.
DO $cleanup$
BEGIN
  IF to_regprocedure('public.submit_seller_application(text,text,text,text,text)') IS NOT NULL THEN
    DROP FUNCTION public.submit_seller_application(text,text,text,text,text);
  END IF;
END;
$cleanup$;

-- 3) Seller application: only a signed-in customer can apply.
CREATE OR REPLACE FUNCTION public.acb_submit_seller_application_v2(
  p_shop_name text,
  p_owner_name text,
  p_phone text,
  p_district text,
  p_address text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_new_id uuid;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_user_id AND role = 'customer'
  ) THEN
    RAISE EXCEPTION 'Please apply using a Customer account';
  END IF;

  IF coalesce(trim(p_shop_name), '') = ''
     OR coalesce(trim(p_owner_name), '') = ''
     OR coalesce(trim(p_phone), '') = ''
     OR coalesce(trim(p_district), '') = ''
     OR coalesce(trim(p_address), '') = '' THEN
    RAISE EXCEPTION 'All seller details are required';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sellers WHERE user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Seller application already exists';
  END IF;

  INSERT INTO public.sellers
    (user_id, shop_name, owner_name, phone, district, address, status)
  VALUES
    (v_user_id, trim(p_shop_name), trim(p_owner_name), trim(p_phone),
     trim(p_district), trim(p_address), 'pending')
  RETURNING id INTO v_new_id;

  RETURN v_new_id;
END;
$$;

-- 4) Remove the legacy seller-status RPC before recreating it.
-- Its old return type differs from the current void-returning version.
DO $cleanup$
BEGIN
  IF to_regprocedure('public.admin_update_seller_status(uuid,text)') IS NOT NULL THEN
    DROP FUNCTION public.admin_update_seller_status(uuid,text);
  END IF;
END;
$cleanup$;

-- 5) Super Admin seller approval also activates the Seller role.
CREATE OR REPLACE FUNCTION public.admin_update_seller_status(
  p_seller_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'super_admin'
  ) THEN
    RAISE EXCEPTION 'Super Admin access required';
  END IF;

  IF p_status NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid seller status';
  END IF;

  UPDATE public.sellers
  SET status = p_status
  WHERE id = p_seller_id
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Seller application not found';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles SET role = 'seller' WHERE id = v_user_id;
  END IF;
END;
$$;

-- 6) Garage applications are customer-only; approval activates Garage role.
CREATE OR REPLACE FUNCTION public.acb_submit_garage_application_v2(
  p_garage_name text,
  p_owner_name text,
  p_phone text,
  p_district text,
  p_address text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_new_id uuid;
BEGIN
  v_user_id := auth.uid();
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_user_id AND role = 'customer'
  ) THEN
    RAISE EXCEPTION 'Please apply using a Customer account';
  END IF;

  IF coalesce(trim(p_garage_name), '') = ''
     OR coalesce(trim(p_owner_name), '') = ''
     OR coalesce(trim(p_phone), '') = ''
     OR coalesce(trim(p_district), '') = ''
     OR coalesce(trim(p_address), '') = '' THEN
    RAISE EXCEPTION 'All garage details are required';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_garage_applications WHERE user_id = v_user_id
  ) THEN
    RAISE EXCEPTION 'Garage application already exists';
  END IF;

  INSERT INTO public.acb_garage_applications
    (user_id, garage_name, owner_name, phone, district, address, status)
  VALUES
    (v_user_id, trim(p_garage_name), trim(p_owner_name), trim(p_phone),
     trim(p_district), trim(p_address), 'pending')
  RETURNING id INTO v_new_id;

  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_garage_status(
  p_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'super_admin'
  ) THEN
    RAISE EXCEPTION 'Super Admin access required';
  END IF;

  IF p_status NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  UPDATE public.acb_garage_applications
  SET status = p_status
  WHERE id = p_id
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Garage application not found';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles SET role = 'garage' WHERE id = v_user_id;
  END IF;
END;
$$;

-- 7) Lock down RPC execution to signed-in users; functions enforce roles internally.
REVOKE ALL ON FUNCTION public.acb_create_customer_profile() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.acb_submit_seller_application_v2(text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_seller_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.acb_submit_garage_application_v2(text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_status(uuid,text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.acb_submit_seller_application_v2(text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_seller_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.acb_submit_garage_application_v2(text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_status(uuid,text) TO authenticated;
