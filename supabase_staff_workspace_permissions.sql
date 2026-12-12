-- AutoCare Bangladesh: permission-checked Staff Admin workspace RPCs.
-- Additive migration: no existing records are deleted or rewritten.

CREATE OR REPLACE FUNCTION public.acb_staff_has_permission(p_permission text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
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
        ELSE false
      END
  );
$$;

CREATE OR REPLACE FUNCTION public.staff_list_marketplace_products()
RETURNS TABLE(id uuid, name text, category text, price numeric, stock integer, active boolean, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('products') THEN
    RAISE EXCEPTION 'Staff product permission required';
  END IF;
  RETURN QUERY
    SELECT p.id, p.name, p.category, p.price, p.stock, p.active, p.created_at
    FROM public.acb_products p
    WHERE p.seller_user_id IS NOT NULL AND p.archived_at IS NULL
    ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_marketplace_product_status(p_product_id uuid, p_active boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('products') THEN
    RAISE EXCEPTION 'Staff product permission required';
  END IF;
  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_product_id
    AND seller_user_id IS NOT NULL
    AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Seller product not found'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_list_marketplace_orders()
RETURNS TABLE(id uuid, customer_name text, customer_phone text, delivery_address text, total_amount numeric, status text, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;
  RETURN QUERY
    SELECT o.id, o.customer_name, o.customer_phone, o.delivery_address, o.total_amount, o.status, o.created_at
    FROM public.acb_orders o
    WHERE o.archived_at IS NULL
    ORDER BY o.created_at DESC;
END;
$$;

-- Staff can move an order through operational stages only.
-- Cancellation, delivery completion and commission-affecting actions remain Super Admin controlled.
CREATE OR REPLACE FUNCTION public.staff_set_order_status(p_order_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;
  IF p_status NOT IN ('confirmed','processing','shipped') THEN
    RAISE EXCEPTION 'Staff may only set confirmed, processing or shipped status';
  END IF;
  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_order_id
    AND archived_at IS NULL
    AND status NOT IN ('cancelled','delivered');
  IF NOT FOUND THEN RAISE EXCEPTION 'Active order not found or cannot be updated'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_list_delivery_jobs()
RETURNS TABLE(id uuid, order_id uuid, delivery_method text, status text, tracking_note text, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('delivery') THEN
    RAISE EXCEPTION 'Staff delivery permission required';
  END IF;
  RETURN QUERY
    SELECT d.id, d.order_id, d.delivery_method, d.status, d.tracking_note, d.created_at
    FROM public.acb_delivery_jobs d
    WHERE d.archived_at IS NULL
    ORDER BY d.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_delivery_details(p_id uuid, p_method text, p_status text, p_note text DEFAULT '')
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('delivery') THEN
    RAISE EXCEPTION 'Staff delivery permission required';
  END IF;
  IF p_method NOT IN ('seller','autocare') THEN RAISE EXCEPTION 'Invalid delivery method'; END IF;
  IF p_status NOT IN ('pending','assigned','picked_up','in_transit','failed') THEN
    RAISE EXCEPTION 'Staff may not mark delivery as delivered';
  END IF;
  UPDATE public.acb_delivery_jobs
  SET delivery_method = p_method,
      status = p_status,
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id AND archived_at IS NULL AND status <> 'delivered';
  IF NOT FOUND THEN RAISE EXCEPTION 'Active delivery job not found or already delivered'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_staff_has_permission(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_marketplace_products() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_marketplace_product_status(uuid,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_marketplace_orders() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_order_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_delivery_jobs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.staff_list_marketplace_products() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_marketplace_product_status(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_list_marketplace_orders() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_order_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_list_delivery_jobs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) TO authenticated;
