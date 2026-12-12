-- AutoCare Bangladesh: seller commission calculation on delivered orders
-- Additive migration. Keeps existing orders and commission rules.

CREATE TABLE IF NOT EXISTS public.acb_order_commissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.acb_orders(id) ON DELETE CASCADE,
  seller_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  gross_amount numeric(12,2) NOT NULL CHECK (gross_amount >= 0),
  rate_percent numeric(5,2) NOT NULL CHECK (rate_percent BETWEEN 0 AND 100),
  commission_amount numeric(12,2) NOT NULL CHECK (commission_amount >= 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','paid','void')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(order_id, seller_user_id)
);

ALTER TABLE public.acb_order_commissions ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.admin_list_order_commissions()
RETURNS SETOF public.acb_order_commissions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY
    SELECT c.* FROM public.acb_order_commissions c
    ORDER BY c.created_at DESC;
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

  IF v_old_status = 'delivered' AND p_status = 'cancelled' THEN
    RAISE EXCEPTION 'Delivered orders cannot be cancelled from this screen';
  END IF;

  IF p_status = 'cancelled' AND v_old_status <> 'cancelled' THEN
    UPDATE public.acb_products p
    SET stock = p.stock + i.quantity
    FROM public.acb_order_items i
    WHERE i.order_id = p_id AND p.id = i.product_id;
  END IF;

  UPDATE public.acb_orders SET status = p_status WHERE id = p_id;

  IF p_status = 'delivered' AND v_old_status <> 'delivered' THEN
    INSERT INTO public.acb_order_commissions
      (order_id, seller_user_id, gross_amount, rate_percent, commission_amount)
    SELECT
      p_id, p.seller_user_id, sum(i.line_total), r.rate_percent,
      round(sum(i.line_total) * r.rate_percent / 100.0, 2)
    FROM public.acb_order_items i
    JOIN public.acb_products p ON p.id = i.product_id
    JOIN public.acb_commission_rules r
      ON r.role = 'seller' AND r.active = true AND r.archived_at IS NULL
    WHERE i.order_id = p_id AND p.seller_user_id IS NOT NULL
    GROUP BY p.seller_user_id, r.rate_percent
    ON CONFLICT (order_id, seller_user_id) DO NOTHING;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_order_commissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_order_commissions() TO authenticated;
REVOKE ALL ON FUNCTION public.admin_set_order_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_order_status(uuid,text) TO authenticated;
