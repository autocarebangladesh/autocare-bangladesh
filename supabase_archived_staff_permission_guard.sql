-- AutoCare Bangladesh: protect archived Staff permission records.
-- Restore an archived permission record from Archive Management before editing it.

CREATE OR REPLACE FUNCTION public.admin_set_staff_permissions(
  p_user_id uuid,
  p_products boolean,
  p_orders boolean,
  p_delivery boolean,
  p_active boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'Staff User ID is required';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id AND role = 'super_admin'
  ) THEN
    RAISE EXCEPTION 'Super Admin permissions cannot be changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id AND role = 'staff_admin' AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_staff_permissions
    WHERE user_id = p_user_id AND archived_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Staff permission is archived; restore it first';
  END IF;

  INSERT INTO public.acb_staff_permissions(
    user_id, can_manage_products, can_manage_orders, can_manage_delivery, active
  )
  VALUES (
    p_user_id, coalesce(p_products,false), coalesce(p_orders,false),
    coalesce(p_delivery,false), coalesce(p_active,true)
  )
  ON CONFLICT (user_id) DO UPDATE
    SET can_manage_products = EXCLUDED.can_manage_products,
        can_manage_orders = EXCLUDED.can_manage_orders,
        can_manage_delivery = EXCLUDED.can_manage_delivery,
        active = EXCLUDED.active
    WHERE public.acb_staff_permissions.archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean) TO authenticated;
