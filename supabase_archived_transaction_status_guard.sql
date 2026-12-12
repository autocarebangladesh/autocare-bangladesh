-- AutoCare Bangladesh: prevent status edits on archived Orders, Payments and Delivery jobs.
-- Existing records and commission calculation behavior are preserved.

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
  WHERE id = p_id AND archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active order not found; restore archived record first';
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

CREATE OR REPLACE FUNCTION public.admin_set_payment_status(p_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('pending','verified','rejected') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  UPDATE public.acb_payments
  SET status = p_status
  WHERE id = p_id AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active payment not found; restore archived record first';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_delivery_details(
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
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_method NOT IN ('seller','autocare') THEN
    RAISE EXCEPTION 'Invalid delivery method';
  END IF;

  IF p_status NOT IN ('pending','assigned','picked_up','in_transit','delivered','failed') THEN
    RAISE EXCEPTION 'Invalid delivery status';
  END IF;

  UPDATE public.acb_delivery_jobs
  SET delivery_method = p_method,
      status = p_status,
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active delivery job not found; restore archived record first';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_order_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_payment_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_order_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_payment_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_delivery_details(uuid,text,text,text) TO authenticated;

-- Also protect the legacy delivery-status RPC so it cannot bypass archive checks.
CREATE OR REPLACE FUNCTION public.admin_set_delivery_status(
  p_id uuid,
  p_status text,
  p_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('pending','assigned','picked_up','in_transit','delivered','failed') THEN
    RAISE EXCEPTION 'Invalid delivery status';
  END IF;

  UPDATE public.acb_delivery_jobs
  SET status = p_status,
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active delivery job not found; restore archived record first';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_delivery_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_delivery_status(uuid,text,text) TO authenticated;
