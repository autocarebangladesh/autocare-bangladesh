-- AutoCare Bangladesh: seller sales and commission summary
-- Read-only, owner-scoped summary. No existing sales or commission data is changed.

CREATE OR REPLACE FUNCTION public.seller_get_my_sales_summary()
RETURNS TABLE (
  order_count bigint,
  total_sales numeric,
  delivered_sales numeric,
  pending_sales numeric,
  pending_commission numeric,
  paid_commission numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='seller' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  WITH sales AS (
    SELECT count(DISTINCT o.id)::bigint AS orders,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status <> 'cancelled'),0)::numeric AS total_value,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status = 'delivered'),0)::numeric AS delivered_value,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status NOT IN ('cancelled','delivered')),0)::numeric AS pending_value
    FROM public.acb_order_items oi
    JOIN public.acb_orders o ON o.id=oi.order_id
    JOIN public.acb_products p ON p.id=oi.product_id
    WHERE p.seller_user_id=v_uid AND p.archived_at IS NULL AND o.archived_at IS NULL
  ), commissions AS (
    SELECT
      coalesce(sum(c.commission_amount) FILTER (WHERE c.status='pending'),0)::numeric AS pending_value,
      coalesce(sum(c.commission_amount) FILTER (WHERE c.status='paid'),0)::numeric AS paid_value
    FROM public.acb_order_commissions c
    WHERE c.seller_user_id=v_uid
  )
  SELECT s.orders,s.total_value,s.delivered_value,s.pending_value,
         c.pending_value,c.paid_value
  FROM sales s CROSS JOIN commissions c;
END;
$function$;

REVOKE ALL ON FUNCTION public.seller_get_my_sales_summary() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.seller_get_my_sales_summary() TO authenticated;
