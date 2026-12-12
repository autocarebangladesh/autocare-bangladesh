-- AutoCare Bangladesh: strengthen seller delivery tracking against archived orders.
-- Replaces existing seller delivery RPCs without deleting or changing stored records.

CREATE OR REPLACE FUNCTION public.seller_list_my_delivery_jobs()
RETURNS TABLE (
  delivery_id uuid,
  order_id uuid,
  delivery_status text,
  tracking_note text,
  customer_name text,
  customer_phone text,
  delivery_address text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  SELECT DISTINCT d.id, d.order_id, d.status, d.tracking_note,
         o.customer_name, o.customer_phone, o.delivery_address, d.created_at
  FROM public.acb_delivery_jobs d
  JOIN public.acb_orders o ON o.id = d.order_id
  JOIN public.acb_order_items oi ON oi.order_id = o.id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
    AND d.archived_at IS NULL
    AND d.delivery_method = 'seller'
  ORDER BY d.created_at DESC
  LIMIT 200;
END;
$$;

CREATE OR REPLACE FUNCTION public.seller_update_my_delivery(
  p_delivery_id uuid,
  p_status text,
  p_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_current_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('assigned','picked_up','in_transit','delivered','failed') THEN
    RAISE EXCEPTION 'Invalid delivery status';
  END IF;

  SELECT d.status INTO v_current_status
  FROM public.acb_delivery_jobs d
  JOIN public.acb_orders o ON o.id = d.order_id
  JOIN public.acb_order_items oi ON oi.order_id = d.order_id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE d.id = p_delivery_id
    AND d.delivery_method = 'seller'
    AND d.archived_at IS NULL
    AND o.archived_at IS NULL
    AND p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
  FOR UPDATE OF d;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active seller delivery job not found';
  END IF;

  IF NOT (
    (v_current_status = 'pending' AND p_status = 'assigned') OR
    (v_current_status = 'assigned' AND p_status IN ('picked_up','failed')) OR
    (v_current_status = 'picked_up' AND p_status IN ('in_transit','failed')) OR
    (v_current_status = 'in_transit' AND p_status IN ('delivered','failed'))
  ) THEN
    RAISE EXCEPTION 'Invalid delivery status transition';
  END IF;

  UPDATE public.acb_delivery_jobs
  SET status = p_status,
      tracking_note = coalesce(left(trim(p_note), 500), '')
  WHERE id = p_delivery_id
    AND archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_list_my_delivery_jobs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.seller_update_my_delivery(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_list_my_delivery_jobs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.seller_update_my_delivery(uuid,text,text) TO authenticated;
