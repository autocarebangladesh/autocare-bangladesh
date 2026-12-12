-- AutoCare Bangladesh: enforce safe Staff Admin status transitions.
-- Additive function replacement only; no tables or existing records are deleted.

CREATE OR REPLACE FUNCTION public.staff_set_order_status(p_order_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old_status text;
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('confirmed','processing','shipped') THEN
    RAISE EXCEPTION 'Staff may only set confirmed, processing or shipped status';
  END IF;

  SELECT o.status INTO v_old_status
  FROM public.acb_orders o
  WHERE o.id = p_order_id
    AND o.archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active order not found';
  END IF;

  IF v_old_status = p_status THEN
    RETURN;
  END IF;

  IF NOT (
    (v_old_status = 'pending' AND p_status = 'confirmed')
    OR (v_old_status = 'confirmed' AND p_status = 'processing')
    OR (v_old_status = 'processing' AND p_status = 'shipped')
  ) THEN
    RAISE EXCEPTION 'Invalid staff order status transition';
  END IF;

  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_delivery_details(
  p_id uuid,
  p_method text,
  p_status text,
  p_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old_status text;
BEGIN
  IF NOT public.acb_staff_has_permission('delivery') THEN
    RAISE EXCEPTION 'Staff delivery permission required';
  END IF;

  IF p_method IS NULL OR p_method NOT IN ('seller','autocare') THEN
    RAISE EXCEPTION 'Invalid delivery method';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('pending','assigned','picked_up','in_transit','failed') THEN
    RAISE EXCEPTION 'Staff may not set this delivery status';
  END IF;

  SELECT d.status INTO v_old_status
  FROM public.acb_delivery_jobs d
  WHERE d.id = p_id
    AND d.archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active delivery job not found';
  END IF;

  IF v_old_status <> p_status AND NOT (
    (v_old_status = 'pending' AND p_status = 'assigned')
    OR (v_old_status = 'assigned' AND p_status IN ('picked_up','failed'))
    OR (v_old_status = 'picked_up' AND p_status IN ('in_transit','failed'))
    OR (v_old_status = 'in_transit' AND p_status = 'failed')
    OR (v_old_status = 'failed' AND p_status = 'assigned')
  ) THEN
    RAISE EXCEPTION 'Invalid staff delivery status transition';
  END IF;

  UPDATE public.acb_delivery_jobs
  SET delivery_method = p_method,
      status = p_status,
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id;
END;
$$;

REVOKE ALL ON FUNCTION public.staff_set_order_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_set_order_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) TO authenticated;
