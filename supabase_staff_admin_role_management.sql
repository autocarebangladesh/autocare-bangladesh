-- AutoCare Bangladesh: Super Admin can promote an existing Customer to Staff Admin.
-- No Auth users are created and no existing Seller/Garage/Super Admin roles are overwritten.

CREATE OR REPLACE FUNCTION public.admin_promote_customer_to_staff(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_user_id IS NULL OR p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Select another existing Customer account';
  END IF;

  UPDATE public.profiles
  SET role = 'staff_admin'
  WHERE id = p_user_id
    AND role = 'customer'
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Customer account not found; existing Seller, Garage and Super Admin roles are not changed';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_revoke_staff_admin(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_user_id IS NULL OR p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'You cannot change your own Super Admin account';
  END IF;

  UPDATE public.profiles
  SET role = 'customer'
  WHERE id = p_user_id
    AND role = 'staff_admin';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Staff Admin account not found';
  END IF;

  UPDATE public.acb_staff_permissions
  SET active = false
  WHERE user_id = p_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_promote_customer_to_staff(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_revoke_staff_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_promote_customer_to_staff(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_revoke_staff_admin(uuid) TO authenticated;
