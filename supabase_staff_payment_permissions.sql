-- AutoCare Bangladesh: dedicated Staff Admin payment permissions
-- Additive migration. Existing staff permissions and payment records are preserved.

ALTER TABLE public.acb_staff_permissions
  ADD COLUMN IF NOT EXISTS can_manage_payments boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.acb_staff_has_permission(p_permission text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.acb_staff_permissions s ON s.user_id = p.id
    WHERE p.id = auth.uid()
      AND p.role = 'staff_admin'
      AND p.archived_at IS NULL
      AND s.active = true
      AND s.archived_at IS NULL
      AND CASE p_permission
        WHEN 'products' THEN s.can_manage_products
        WHEN 'orders' THEN s.can_manage_orders
        WHEN 'delivery' THEN s.can_manage_delivery
        WHEN 'payments' THEN s.can_manage_payments
        ELSE false
      END
  );
$function$;

CREATE OR REPLACE FUNCTION public.staff_list_payment_records()
RETURNS TABLE (
  id uuid,
  order_id uuid,
  amount numeric,
  method text,
  reference text,
  status text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.acb_staff_has_permission('payments') THEN
    RAISE EXCEPTION 'Staff payment permission required';
  END IF;

  RETURN QUERY
  SELECT p.id,p.order_id,p.amount,p.method,p.reference,p.status,p.created_at
  FROM public.acb_payments p
  WHERE p.archived_at IS NULL
  ORDER BY p.created_at DESC
  LIMIT 500;
END;
$function$;

CREATE OR REPLACE FUNCTION public.staff_set_payment_status(p_id uuid,p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.acb_staff_has_permission('payments') THEN
    RAISE EXCEPTION 'Staff payment permission required';
  END IF;

  IF p_status NOT IN ('verified','rejected') THEN
    RAISE EXCEPTION 'Staff may only verify or reject payment';
  END IF;

  UPDATE public.acb_payments p
  SET status = p_status
  WHERE p.id = p_id
    AND p.archived_at IS NULL
    AND p.status = 'pending'
    AND EXISTS (
      SELECT 1 FROM public.acb_orders o
      WHERE o.id = p.order_id
        AND o.status <> 'cancelled'
        AND o.archived_at IS NULL
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending payment or active order not found';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_staff_permissions(
  p_user_id uuid,
  p_products boolean,
  p_orders boolean,
  p_delivery boolean,
  p_active boolean,
  p_payments boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id=p_user_id AND role='super_admin') THEN
    RAISE EXCEPTION 'Super Admin permissions cannot be changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id=p_user_id AND role='staff_admin' AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Staff Admin account required';
  END IF;

  INSERT INTO public.acb_staff_permissions
    (user_id,can_manage_products,can_manage_orders,can_manage_delivery,can_manage_payments,active)
  VALUES
    (p_user_id,coalesce(p_products,false),coalesce(p_orders,false),coalesce(p_delivery,false),coalesce(p_payments,false),coalesce(p_active,true))
  ON CONFLICT (user_id) DO UPDATE SET
    can_manage_products=excluded.can_manage_products,
    can_manage_orders=excluded.can_manage_orders,
    can_manage_delivery=excluded.can_manage_delivery,
    can_manage_payments=excluded.can_manage_payments,
    active=excluded.active;
END;
$function$;

REVOKE ALL ON FUNCTION public.staff_list_payment_records() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.staff_set_payment_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.staff_list_payment_records() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_payment_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) TO authenticated;
