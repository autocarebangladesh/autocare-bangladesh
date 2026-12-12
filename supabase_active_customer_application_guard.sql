-- AutoCare Bangladesh: require active Customer accounts for Seller/Garage applications.
-- Archived customers cannot bypass the homepage login guard through the application forms.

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
    WHERE id = v_user_id AND role = 'customer' AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer account required to apply as Seller';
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
    WHERE id = v_user_id AND role = 'customer' AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer account required to apply as Garage';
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

REVOKE ALL ON FUNCTION public.acb_submit_seller_application_v2(text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.acb_submit_garage_application_v2(text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acb_submit_seller_application_v2(text,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.acb_submit_garage_application_v2(text,text,text,text,text) TO authenticated;
