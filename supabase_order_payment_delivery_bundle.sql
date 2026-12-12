-- AutoCare Bangladesh: consolidated Order, Payment, Delivery and Staff Permission setup
-- Run this complete SQL file in Supabase SQL Editor.
-- Safe to rerun: uses additive table/column setup and CREATE OR REPLACE functions.
-- Existing orders, payments, stock, delivery jobs and commission records are preserved.


-- SECTION 1: Customer order creation and stock reservation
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
AS $function$
DECLARE
  v_user_id uuid;
  v_order_id uuid;
  v_product_id uuid;
  v_quantity integer;
  v_product_name text;
  v_product_price numeric(12,2);
  v_product_stock integer;
  v_total numeric(12,2) := 0;
BEGIN
  v_user_id := auth.uid();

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

  FOR v_product_id, v_quantity IN
    SELECT x.product_id, x.quantity
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid, quantity integer)
  LOOP
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity < 1 OR v_quantity > 999 THEN
      RAISE EXCEPTION 'Invalid product or quantity';
    END IF;

    SELECT p.name, p.price, p.stock
      INTO v_product_name, v_product_price, v_product_stock
    FROM public.acb_products AS p
    WHERE p.id = v_product_id AND p.active = true
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'A selected product is no longer available';
    END IF;

    IF v_product_stock < v_quantity THEN
      RAISE EXCEPTION 'Insufficient stock for product: %', v_product_name;
    END IF;

    INSERT INTO public.acb_order_items (
      order_id, product_id, product_name, unit_price, quantity, line_total
    )
    VALUES (
      v_order_id, v_product_id, v_product_name, v_product_price,
      v_quantity, v_product_price * v_quantity
    );

    UPDATE public.acb_products
    SET stock = stock - v_quantity
    WHERE id = v_product_id;

    v_total := v_total + (v_product_price * v_quantity);
  END LOOP;

  UPDATE public.acb_orders
  SET total_amount = v_total
  WHERE id = v_order_id;

  RETURN v_order_id;
END;
$function$
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = '';


REVOKE ALL ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) TO authenticated;


-- Harden customer order creation against archived customers and archived products.
CREATE OR REPLACE FUNCTION public.submit_customer_order(
  p_customer_name text,p_phone text,p_address text,p_note text,p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_order_id uuid;
  v_product_id uuid;
  v_quantity integer;
  v_product_name text;
  v_product_price numeric(12,2);
  v_product_stock integer;
  v_total numeric(12,2) := 0;
BEGIN
  IF v_user_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_user_id AND p.role='customer' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer login required';
  END IF;
  IF coalesce(trim(p_customer_name),'')='' OR coalesce(trim(p_phone),'')='' OR coalesce(trim(p_address),'')='' THEN
    RAISE EXCEPTION 'Name, phone and delivery address are required';
  END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Items must be a JSON array';
  END IF;
  IF jsonb_array_length(p_items)<1 OR jsonb_array_length(p_items)>30 THEN
    RAISE EXCEPTION 'Select between 1 and 30 products';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_to_recordset(p_items) AS x(product_id uuid,quantity integer)
    GROUP BY product_id HAVING count(*)>1
  ) THEN
    RAISE EXCEPTION 'Duplicate product in order';
  END IF;
  INSERT INTO public.acb_orders(
    customer_id,total_amount,status,customer_name,customer_phone,delivery_address,customer_note
  )
  VALUES(v_user_id,0,'pending',trim(p_customer_name),trim(p_phone),trim(p_address),left(coalesce(trim(p_note),''),1000))
  RETURNING id INTO v_order_id;
  FOR v_product_id,v_quantity IN
    SELECT x.product_id,x.quantity FROM jsonb_to_recordset(p_items) AS x(product_id uuid,quantity integer)
  LOOP
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity<1 OR v_quantity>999 THEN
      RAISE EXCEPTION 'Invalid product or quantity';
    END IF;
    SELECT p.name,p.price,p.stock INTO v_product_name,v_product_price,v_product_stock
    FROM public.acb_products p
    WHERE p.id=v_product_id AND p.active=true AND p.archived_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'A selected product is no longer available'; END IF;
    IF v_product_stock<v_quantity THEN RAISE EXCEPTION 'Insufficient stock for product: %',v_product_name; END IF;
    INSERT INTO public.acb_order_items(order_id,product_id,product_name,unit_price,quantity,line_total)
    VALUES(v_order_id,v_product_id,v_product_name,v_product_price,v_quantity,v_product_price*v_quantity);
    UPDATE public.acb_products SET stock=stock-v_quantity WHERE id=v_product_id;
    v_total:=v_total+(v_product_price*v_quantity);
  END LOOP;
  UPDATE public.acb_orders SET total_amount=v_total WHERE id=v_order_id;
  RETURN v_order_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) TO authenticated;

-- SECTION 2: Admin order status and cancellation stock restoration
-- AutoCare Bangladesh: order detail and safe stock restoration on cancellation
-- Safe additive migration: does not delete or drop any data.

CREATE OR REPLACE FUNCTION public.admin_list_order_items(p_order_id uuid)
RETURNS TABLE (
  product_name text,
  unit_price numeric,
  quantity integer,
  line_total numeric
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF NOT EXISTS (SELECT 1 FROM public.acb_orders WHERE id = p_order_id) THEN
    RAISE EXCEPTION 'Order not found';
  END IF;
  RETURN QUERY
    SELECT i.product_name, i.unit_price, i.quantity, i.line_total
    FROM public.acb_order_items i
    WHERE i.order_id = p_order_id
    ORDER BY i.created_at;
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

  -- Restore reserved stock exactly once when an order is cancelled.
  IF p_status = 'cancelled' AND v_old_status <> 'cancelled' THEN
    UPDATE public.acb_products p
    SET stock = p.stock + i.quantity
    FROM public.acb_order_items i
    WHERE i.order_id = p_id
      AND p.id = i.product_id;
  END IF;

  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_order_items(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_order_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_order_items(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_order_status(uuid,text) TO authenticated;


-- SECTION 3: Customer payment submission and delivery job trigger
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


-- SECTION 4: Super Admin delivery assignment
-- AutoCare Bangladesh: Admin delivery assignment and tracking controls
-- Super Admin can choose seller or AutoCare delivery and update its status/note.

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
AS $function$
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
  WHERE id = p_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery job not found';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_delivery_details(uuid,text,text,text) TO authenticated;


-- SECTION 5: Delivered-order commission calculation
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


-- SECTION 6: Permission-checked Staff workspace
-- AutoCare Bangladesh: permission-checked Staff Admin workspace RPCs.
-- Additive migration: no existing records are deleted or rewritten.

CREATE OR REPLACE FUNCTION public.acb_staff_has_permission(p_permission text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.acb_staff_permissions s ON s.user_id = p.id
    WHERE p.id = auth.uid()
      AND p.role = 'staff_admin'
      AND p.archived_at IS NULL
      AND s.active = true
      AND s.archived_at IS NULL
      AND CASE p_permission
        WHEN 'products' THEN s.can_manage_products
        WHEN 'orders' THEN s.can_manage_orders
        WHEN 'delivery' THEN s.can_manage_delivery
        ELSE false
      END
  );
$$;

CREATE OR REPLACE FUNCTION public.staff_list_marketplace_products()
RETURNS TABLE(id uuid, name text, category text, price numeric, stock integer, active boolean, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('products') THEN
    RAISE EXCEPTION 'Staff product permission required';
  END IF;
  RETURN QUERY
    SELECT p.id, p.name, p.category, p.price, p.stock, p.active, p.created_at
    FROM public.acb_products p
    WHERE p.seller_user_id IS NOT NULL AND p.archived_at IS NULL
    ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_marketplace_product_status(p_product_id uuid, p_active boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('products') THEN
    RAISE EXCEPTION 'Staff product permission required';
  END IF;
  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_product_id
    AND seller_user_id IS NOT NULL
    AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Seller product not found'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_list_marketplace_orders()
RETURNS TABLE(id uuid, customer_name text, customer_phone text, delivery_address text, total_amount numeric, status text, created_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;
  RETURN QUERY
    SELECT o.id, o.customer_name, o.customer_phone, o.delivery_address, o.total_amount, o.status, o.created_at
    FROM public.acb_orders o
    WHERE o.archived_at IS NULL
    ORDER BY o.created_at DESC;
END;
$$;

-- Staff can move an order through operational stages only.
-- Cancellation, delivery completion and commission-affecting actions remain Super Admin controlled.
CREATE OR REPLACE FUNCTION public.staff_set_order_status(p_order_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;
  IF p_status NOT IN ('confirmed','processing','shipped') THEN
    RAISE EXCEPTION 'Staff may only set confirmed, processing or shipped status';
  END IF;
  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_order_id
    AND archived_at IS NULL
    AND status NOT IN ('cancelled','delivered');
  IF NOT FOUND THEN RAISE EXCEPTION 'Active order not found or cannot be updated'; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_list_delivery_jobs()
RETURNS TABLE(id uuid, order_id uuid, delivery_method text, status text, tracking_note text, created_at timestamptz)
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
    WHERE d.archived_at IS NULL
    ORDER BY d.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_set_delivery_details(p_id uuid, p_method text, p_status text, p_note text DEFAULT '')
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.acb_staff_has_permission('delivery') THEN
    RAISE EXCEPTION 'Staff delivery permission required';
  END IF;
  IF p_method NOT IN ('seller','autocare') THEN RAISE EXCEPTION 'Invalid delivery method'; END IF;
  IF p_status NOT IN ('pending','assigned','picked_up','in_transit','failed') THEN
    RAISE EXCEPTION 'Staff may not mark delivery as delivered';
  END IF;
  UPDATE public.acb_delivery_jobs
  SET delivery_method = p_method,
      status = p_status,
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id AND archived_at IS NULL AND status <> 'delivered';
  IF NOT FOUND THEN RAISE EXCEPTION 'Active delivery job not found or already delivered'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_staff_has_permission(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_marketplace_products() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_marketplace_product_status(uuid,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_marketplace_orders() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_order_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_list_delivery_jobs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.staff_list_marketplace_products() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_marketplace_product_status(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_list_marketplace_orders() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_order_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_list_delivery_jobs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) TO authenticated;


-- SECTION 7: Dedicated Staff Payment permission
-- AutoCare Bangladesh: dedicated Staff Admin payment permissions
-- Additive migration. Existing staff permissions and payment records are preserved.

ALTER TABLE public.acb_staff_permissions
  ADD COLUMN IF NOT EXISTS can_manage_payments boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.acb_staff_has_permission(p_permission text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.acb_staff_permissions s ON s.user_id = p.id
    WHERE p.id = auth.uid()
      AND p.role = 'staff_admin'
      AND p.archived_at IS NULL
      AND s.active = true
      AND s.archived_at IS NULL
      AND CASE p_permission
        WHEN 'products' THEN s.can_manage_products
        WHEN 'orders' THEN s.can_manage_orders
        WHEN 'delivery' THEN s.can_manage_delivery
        WHEN 'payments' THEN s.can_manage_payments
        ELSE false
      END
  );
$function$;

CREATE OR REPLACE FUNCTION public.staff_list_payment_records()
RETURNS TABLE (
  id uuid,
  order_id uuid,
  amount numeric,
  method text,
  reference text,
  status text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.acb_staff_has_permission('payments') THEN
    RAISE EXCEPTION 'Staff payment permission required';
  END IF;

  RETURN QUERY
  SELECT p.id,p.order_id,p.amount,p.method,p.reference,p.status,p.created_at
  FROM public.acb_payments p
  WHERE p.archived_at IS NULL
  ORDER BY p.created_at DESC
  LIMIT 500;
END;
$function$;

CREATE OR REPLACE FUNCTION public.staff_set_payment_status(p_id uuid,p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NOT public.acb_staff_has_permission('payments') THEN
    RAISE EXCEPTION 'Staff payment permission required';
  END IF;

  IF p_status NOT IN ('verified','rejected') THEN
    RAISE EXCEPTION 'Staff may only verify or reject payment';
  END IF;

  UPDATE public.acb_payments p
  SET status = p_status
  WHERE p.id = p_id
    AND p.archived_at IS NULL
    AND p.status = 'pending'
    AND EXISTS (
      SELECT 1 FROM public.acb_orders o
      WHERE o.id = p.order_id
        AND o.status <> 'cancelled'
        AND o.archived_at IS NULL
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending payment or active order not found';
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_staff_permissions(
  p_user_id uuid,
  p_products boolean,
  p_orders boolean,
  p_delivery boolean,
  p_active boolean,
  p_payments boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id=p_user_id AND role='super_admin') THEN
    RAISE EXCEPTION 'Super Admin permissions cannot be changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id=p_user_id AND role='staff_admin' AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Staff Admin account required';
  END IF;

  INSERT INTO public.acb_staff_permissions
    (user_id,can_manage_products,can_manage_orders,can_manage_delivery,can_manage_payments,active)
  VALUES
    (p_user_id,coalesce(p_products,false),coalesce(p_orders,false),coalesce(p_delivery,false),coalesce(p_payments,false),coalesce(p_active,true))
  ON CONFLICT (user_id) DO UPDATE SET
    can_manage_products=excluded.can_manage_products,
    can_manage_orders=excluded.can_manage_orders,
    can_manage_delivery=excluded.can_manage_delivery,
    can_manage_payments=excluded.can_manage_payments,
    active=excluded.active;
END;
$function$;

REVOKE ALL ON FUNCTION public.staff_list_payment_records() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.staff_set_payment_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.staff_list_payment_records() TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_payment_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) TO authenticated;


-- AutoCare Bangladesh: order, payment and delivery completion safeguards
-- Run after the staff payment permission setup above. Additive/replacement RPCs only.

CREATE OR REPLACE FUNCTION public.admin_set_payment_status(p_id uuid,p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_order_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('verified','rejected') THEN
    RAISE EXCEPTION 'Only pending payments can be verified or rejected';
  END IF;

  SELECT p.order_id INTO v_order_id
  FROM public.acb_payments p
  JOIN public.acb_orders o ON o.id=p.order_id
  WHERE p.id=p_id
    AND p.status='pending'
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
    AND o.status <> 'cancelled'
  FOR UPDATE OF p,o;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending payment for an active order was not found';
  END IF;

  UPDATE public.acb_payments
  SET status=p_status
  WHERE id=p_id AND status='pending' AND archived_at IS NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.staff_set_payment_status(p_id uuid,p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_order_id uuid;
BEGIN
  IF NOT public.acb_staff_has_permission('payments') THEN
    RAISE EXCEPTION 'Staff payment permission required';
  END IF;

  IF p_status NOT IN ('verified','rejected') THEN
    RAISE EXCEPTION 'Staff may only verify or reject payment';
  END IF;

  SELECT p.order_id INTO v_order_id
  FROM public.acb_payments p
  JOIN public.acb_orders o ON o.id=p.order_id
  WHERE p.id=p_id
    AND p.status='pending'
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
    AND o.status <> 'cancelled'
  FOR UPDATE OF p,o;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending payment for an active order was not found';
  END IF;

  UPDATE public.acb_payments
  SET status=p_status
  WHERE id=p_id AND status='pending' AND archived_at IS NULL;
END;
$function$;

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
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order_total numeric(12,2);
  v_order_status text;
  v_payment_id uuid;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='customer' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer login required';
  END IF;

  IF p_method NOT IN ('Cash on Delivery','Mobile Banking','Bank Transfer') THEN
    RAISE EXCEPTION 'Invalid payment method';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'Invalid payment amount';
  END IF;

  SELECT o.total_amount,o.status
  INTO v_order_total,v_order_status
  FROM public.acb_orders o
  WHERE o.id=p_order_id
    AND o.customer_id=v_uid
    AND o.archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active order not found for this customer';
  END IF;

  IF v_order_status='cancelled' THEN
    RAISE EXCEPTION 'Cancelled order cannot receive payment';
  END IF;

  IF round(p_amount,2)<>round(v_order_total,2) THEN
    RAISE EXCEPTION 'Payment amount must match the order total';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_payments p
    WHERE p.order_id=p_order_id
      AND p.archived_at IS NULL
      AND p.status IN ('pending','verified')
  ) THEN
    RAISE EXCEPTION 'Payment information already submitted for this order';
  END IF;

  INSERT INTO public.acb_payments(order_id,amount,method,reference,status)
  VALUES(p_order_id,p_amount,p_method,left(coalesce(trim(p_reference),''),200),'pending')
  RETURNING id INTO v_payment_id;

  RETURN v_payment_id;
END;
$function$;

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
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='customer' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Customer login required';
  END IF;

  RETURN QUERY
  SELECT o.id,o.total_amount,o.status,o.created_at,pay.status,del.status
  FROM public.acb_orders o
  LEFT JOIN LATERAL (
    SELECT p.status FROM public.acb_payments p
    WHERE p.order_id=o.id AND p.archived_at IS NULL
    ORDER BY p.created_at DESC LIMIT 1
  ) pay ON true
  LEFT JOIN LATERAL (
    SELECT d.status FROM public.acb_delivery_jobs d
    WHERE d.order_id=o.id AND d.archived_at IS NULL
    ORDER BY d.created_at DESC LIMIT 1
  ) del ON true
  WHERE o.customer_id=v_uid AND o.archived_at IS NULL
  ORDER BY o.created_at DESC
  LIMIT 100;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_payment_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.staff_set_payment_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.submit_order_payment(uuid,numeric,text,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.customer_list_my_orders() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_set_payment_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_payment_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_order_payment(uuid,numeric,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_list_my_orders() TO authenticated;
