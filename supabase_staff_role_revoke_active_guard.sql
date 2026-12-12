-- AutoCare Bangladesh: restrict Staff Admin revocation to active, non-archived staff.
-- Existing users and permission records are preserved.

CREATE OR REPLACE FUNCTION public.admin_revoke_staff_admin(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_user_id IS NULL OR p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Invalid Staff Admin account';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id AND role = 'super_admin'
  ) THEN
    RAISE EXCEPTION 'Super Admin account cannot be changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id
      AND role = 'staff_admin'
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_staff_permissions
    WHERE user_id = p_user_id
      AND archived_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Staff permission is archived; restore it before changing the role';
  END IF;

  UPDATE public.profiles
  SET role = 'customer'
  WHERE id = p_user_id
    AND role = 'staff_admin'
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;

  UPDATE public.acb_staff_permissions
  SET active = false
  WHERE user_id = p_user_id
    AND archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_revoke_staff_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revoke_staff_admin(uuid) TO authenticated;
