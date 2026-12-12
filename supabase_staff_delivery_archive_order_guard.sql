-- AutoCare Bangladesh: Staff delivery access must exclude archived parent orders.
-- Keeps existing delivery records unchanged.

CREATE OR REPLACE FUNCTION public.staff_list_delivery_jobs()
RETURNS TABLE(
  id uuid,
  order_id uuid,
  delivery_method text,
  status text,
  tracking_note text,
  created_at timestamptz
)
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
  JOIN public.acb_orders o ON o.id = d.order_id
  WHERE d.archived_at IS NULL
    AND o.archived_at IS NULL
  ORDER BY d.created_at DESC
  LIMIT 500;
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
  JOIN public.acb_orders o ON o.id = d.order_id
  WHERE d.id = p_id
    AND d.archived_at IS NULL
    AND o.archived_at IS NULL
  FOR UPDATE OF d;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active delivery job and order not found';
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
      tracking_note = coalesce(left(trim(p_note), 500), '')
  WHERE id = p_id
    AND archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.staff_list_delivery_jobs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_list_delivery_jobs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) TO authenticated;
