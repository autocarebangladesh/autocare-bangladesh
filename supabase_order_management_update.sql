-- AutoCare Bangladesh: order detail and safe stock restoration on cancellation
-- Safe additive migration: does not delete or drop any data.

CREATE OR REPLACE FUNCTION public.admin_list_order_items(p_order_id uuid)
RETURNS TABLE (
  product_name text,
  unit_price numeric,
  quantity integer,
  line_total numeric
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF NOT EXISTS (SELECT 1 FROM public.acb_orders WHERE id = p_order_id) THEN
    RAISE EXCEPTION 'Order not found';
  END IF;
  RETURN QUERY
    SELECT i.product_name, i.unit_price, i.quantity, i.line_total
    FROM public.acb_order_items i
    WHERE i.order_id = p_order_id
    ORDER BY i.created_at;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_order_status(p_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old_status text;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('pending','confirmed','processing','shipped','delivered','cancelled') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  SELECT status INTO v_old_status
  FROM public.acb_orders
  WHERE id = p_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found';
  END IF;

  IF v_old_status = 'cancelled' AND p_status <> 'cancelled' THEN
    RAISE EXCEPTION 'Cancelled orders cannot be reopened automatically';
  END IF;

  -- Restore reserved stock exactly once when an order is cancelled.
  IF p_status = 'cancelled' AND v_old_status <> 'cancelled' THEN
    UPDATE public.acb_products p
    SET stock = p.stock + i.quantity
    FROM public.acb_order_items i
    WHERE i.order_id = p_id
      AND p.id = i.product_id;
  END IF;

  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_order_items(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_order_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_order_items(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_order_status(uuid,text) TO authenticated;
