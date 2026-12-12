-- AutoCare Bangladesh: non-destructive seller approval RPC fix
-- Uses a new function name to avoid changing the return type of an existing function.
-- Safe to run without dropping functions or deleting data.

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
    UPDATE public.profiles
    SET role = 'seller'
    WHERE id = v_user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_seller_status_v2(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_status_v2(uuid, text) TO authenticated;
