-- AutoCare Bangladesh: hide archived records from active customer order history.
-- Safe function replacement. Preserves all orders, payments and delivery records.

CREATE OR REPLACE FUNCTION public.customer_list_my_orders()
RETURNS TABLE (
  order_id uuid,
  total_amount numeric,
  order_status text,
  created_at timestamptz,
  payment_status text,
  delivery_status text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Customer login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = v_uid
      AND p.role = 'customer'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer account required';
  END IF;

  RETURN QUERY
  SELECT
    o.id,
    o.total_amount,
    o.status,
    o.created_at,
    pay.status,
    del.status
  FROM public.acb_orders o
  LEFT JOIN LATERAL (
    SELECT p.status
    FROM public.acb_payments p
    WHERE p.order_id = o.id
      AND p.archived_at IS NULL
    ORDER BY p.created_at DESC
    LIMIT 1
  ) pay ON true
  LEFT JOIN LATERAL (
    SELECT d.status
    FROM public.acb_delivery_jobs d
    WHERE d.order_id = o.id
      AND d.archived_at IS NULL
    ORDER BY d.created_at DESC
    LIMIT 1
  ) del ON true
  WHERE o.customer_id = v_uid
    AND o.archived_at IS NULL
  ORDER BY o.created_at DESC
  LIMIT 100;
END;
$function$;

REVOKE ALL ON FUNCTION public.customer_list_my_orders() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_list_my_orders() TO authenticated;
