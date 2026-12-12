-- AutoCare Bangladesh: customer payment submission and automatic delivery job
-- Additive migration. No existing records or functions are dropped.

CREATE OR REPLACE FUNCTION public.acb_create_delivery_job_for_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.acb_delivery_jobs(order_id, delivery_method, status, tracking_note)
  VALUES (NEW.id, 'seller', 'pending', 'নতুন অর্ডার: ডেলিভারি বরাদ্দের অপেক্ষায়');
  RETURN NEW;
END;
$$;

DO $trigger_setup$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_order_create_delivery_job'
      AND tgrelid = 'public.acb_orders'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_order_create_delivery_job
    AFTER INSERT ON public.acb_orders
    FOR EACH ROW
    EXECUTE FUNCTION public.acb_create_delivery_job_for_order();
  END IF;
END;
$trigger_setup$;

CREATE OR REPLACE FUNCTION public.submit_order_payment(
  p_order_id uuid,
  p_amount numeric,
  p_method text,
  p_reference text DEFAULT ''
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_order_total numeric(12,2);
  v_order_status text;
  v_payment_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Customer login required';
  END IF;

  IF p_method NOT IN ('Cash on Delivery', 'Mobile Banking', 'Bank Transfer') THEN
    RAISE EXCEPTION 'Invalid payment method';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Invalid payment amount';
  END IF;

  SELECT total_amount, status
    INTO v_order_total, v_order_status
  FROM public.acb_orders
  WHERE id = p_order_id AND customer_id = v_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found for this customer';
  END IF;

  IF v_order_status = 'cancelled' THEN
    RAISE EXCEPTION 'Cancelled order cannot receive payment';
  END IF;

  IF round(p_amount, 2) <> round(v_order_total, 2) THEN
    RAISE EXCEPTION 'Payment amount must match the order total';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_payments
    WHERE order_id = p_order_id AND status IN ('pending', 'verified')
  ) THEN
    RAISE EXCEPTION 'Payment information already submitted for this order';
  END IF;

  INSERT INTO public.acb_payments(order_id, amount, method, reference, status)
  VALUES (p_order_id, p_amount, p_method, coalesce(trim(p_reference), ''), 'pending')
  RETURNING id INTO v_payment_id;

  RETURN v_payment_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_order_payment(uuid,numeric,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_order_payment(uuid,numeric,text,text) TO authenticated;
