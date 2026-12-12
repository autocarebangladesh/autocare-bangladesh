-- AutoCare Bangladesh: secure customer ordering
-- Run this entire file once in Supabase SQL Editor as project owner.
-- No existing tables or data are dropped.

ALTER TABLE public.acb_orders
  ADD COLUMN IF NOT EXISTS customer_name text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS customer_phone text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS delivery_address text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS customer_note text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS public.acb_order_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.acb_orders(id) ON DELETE CASCADE,
  product_id uuid NOT NULL REFERENCES public.acb_products(id) ON DELETE RESTRICT,
  product_name text NOT NULL,
  unit_price numeric(12,2) NOT NULL CHECK (unit_price >= 0),
  quantity integer NOT NULL CHECK (quantity > 0),
  line_total numeric(12,2) NOT NULL CHECK (line_total >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.acb_order_items ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.submit_customer_order(
  p_customer_name text,
  p_phone text,
  p_address text,
  p_note text,
  p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order_id uuid;
  v_item record;
  v_product public.acb_products%ROWTYPE;
  v_total numeric(12,2) := 0;
  v_count integer := 0;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Customer login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_user_id AND role = 'customer'
  ) THEN
    RAISE EXCEPTION 'Customer account required';
  END IF;

  IF coalesce(trim(p_customer_name), '') = ''
     OR coalesce(trim(p_phone), '') = ''
     OR coalesce(trim(p_address), '') = '' THEN
    RAISE EXCEPTION 'Name, phone and delivery address are required';
  END IF;

  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_items) < 1
     OR jsonb_array_length(p_items) > 30 THEN
    RAISE EXCEPTION 'Select between 1 and 30 products';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, quantity integer)
    GROUP BY product_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate product in order';
  END IF;

  INSERT INTO public.acb_orders (
    customer_id, total_amount, status, customer_name,
    customer_phone, delivery_address, customer_note
  )
  VALUES (
    v_user_id, 0, 'pending', trim(p_customer_name),
    trim(p_phone), trim(p_address), coalesce(trim(p_note), '')
  )
  RETURNING id INTO v_order_id;

  FOR v_item IN
    SELECT x.product_id, x.quantity
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, quantity integer)
  LOOP
    IF v_item.product_id IS NULL OR v_item.quantity IS NULL OR v_item.quantity < 1 OR v_item.quantity > 999 THEN
      RAISE EXCEPTION 'Invalid product or quantity';
    END IF;

    SELECT * INTO v_product
    FROM public.acb_products
    WHERE id = v_item.product_id AND active = true
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'A selected product is no longer available';
    END IF;

    IF v_product.stock < v_item.quantity THEN
      RAISE EXCEPTION 'Insufficient stock for product: %', v_product.name;
    END IF;

    INSERT INTO public.acb_order_items (
      order_id, product_id, product_name, unit_price, quantity, line_total
    )
    VALUES (
      v_order_id, v_product.id, v_product.name, v_product.price,
      v_item.quantity, v_product.price * v_item.quantity
    );

    UPDATE public.acb_products
    SET stock = stock - v_item.quantity
    WHERE id = v_product.id;

    v_total := v_total + (v_product.price * v_item.quantity);
    v_count := v_count + 1;
  END LOOP;

  IF v_count = 0 THEN
    RAISE EXCEPTION 'No valid products selected';
  END IF;

  UPDATE public.acb_orders
  SET total_amount = v_total
  WHERE id = v_order_id;

  RETURN v_order_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) TO authenticated;
