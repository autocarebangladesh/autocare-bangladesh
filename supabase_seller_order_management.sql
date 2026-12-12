-- AutoCare Bangladesh: seller order-item fulfilment management
-- Additive migration. Sellers can update only their own order items.

ALTER TABLE public.acb_order_items
  ADD COLUMN IF NOT EXISTS seller_status text NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS seller_note text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS seller_updated_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.acb_order_items'::regclass
      AND conname = 'acb_order_items_seller_status_check'
  ) THEN
    ALTER TABLE public.acb_order_items
      ADD CONSTRAINT acb_order_items_seller_status_check
      CHECK (seller_status IN ('pending','accepted','preparing','ready_for_dispatch','rejected'));
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.seller_list_my_order_items_v2()
RETURNS TABLE (
  order_item_id uuid,
  order_id uuid,
  product_name text,
  quantity integer,
  line_total numeric,
  order_status text,
  seller_status text,
  seller_note text,
  customer_name text,
  customer_phone text,
  delivery_address text,
  order_created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.role = 'seller' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  SELECT oi.id, o.id, oi.product_name, oi.quantity, oi.line_total,
         o.status, oi.seller_status, oi.seller_note,
         o.customer_name, o.customer_phone, o.delivery_address, o.created_at
  FROM public.acb_order_items oi
  JOIN public.acb_orders o ON o.id = oi.order_id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
  ORDER BY o.created_at DESC
  LIMIT 200;
END;
$$;

CREATE OR REPLACE FUNCTION public.seller_update_my_order_item_status(
  p_item_id uuid,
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
  v_order_status text;
  v_product_id uuid;
  v_quantity integer;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.role = 'seller' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  SELECT oi.seller_status, o.status, oi.product_id, oi.quantity
    INTO v_old_status, v_order_status, v_product_id, v_quantity
  FROM public.acb_order_items oi
  JOIN public.acb_orders o ON o.id = oi.order_id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE oi.id = p_item_id
    AND p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
  FOR UPDATE OF oi;

  IF NOT FOUND THEN RAISE EXCEPTION 'Your order item was not found'; END IF;
  IF v_order_status IN ('cancelled','delivered') THEN
    RAISE EXCEPTION 'This order can no longer be changed';
  END IF;

  IF NOT (
    (v_old_status = 'pending' AND p_status IN ('accepted','rejected')) OR
    (v_old_status = 'accepted' AND p_status = 'preparing') OR
    (v_old_status = 'preparing' AND p_status = 'ready_for_dispatch')
  ) THEN
    RAISE EXCEPTION 'Invalid seller order status transition';
  END IF;

  IF p_status = 'rejected' THEN
    UPDATE public.acb_products
    SET stock = stock + v_quantity
    WHERE id = v_product_id AND seller_user_id = auth.uid();
  END IF;

  UPDATE public.acb_order_items
  SET seller_status = p_status,
      seller_note = coalesce(left(trim(p_note), 500), ''),
      seller_updated_at = now()
  WHERE id = p_item_id;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_list_my_order_items_v2() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.seller_update_my_order_item_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_list_my_order_items_v2() TO authenticated;
GRANT EXECUTE ON FUNCTION public.seller_update_my_order_item_status(uuid,text,text) TO authenticated;
