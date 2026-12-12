-- AutoCare Bangladesh: block approval/rejection changes on archived Seller/Garage applications.
-- Existing records are preserved; archived applications must be restored first.

CREATE OR REPLACE FUNCTION public.admin_set_seller_status_v2(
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
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Invalid seller status';
  END IF;

  UPDATE public.sellers
  SET status = p_status
  WHERE id = p_seller_id
    AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Seller application not found; restore archived record first';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles
    SET role = 'seller', archived_at = NULL
    WHERE id = v_user_id;
  END IF;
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
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Invalid garage status';
  END IF;

  UPDATE public.acb_garage_applications
  SET status = p_status
  WHERE id = p_id
    AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Garage application not found; restore archived record first';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles
    SET role = 'garage', archived_at = NULL
    WHERE id = v_user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_seller_status_v2(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_status_v2(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_status(uuid,text) TO authenticated;
