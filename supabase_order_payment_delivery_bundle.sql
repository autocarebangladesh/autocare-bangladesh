-- AutoCare Bangladesh: Staff Payment, Order & Payment Review bundle
-- Run this complete file once in Supabase SQL Editor.
-- Includes Staff payment permissions and active-order payment safeguards.
-- No existing business records are deleted.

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


-- Harden customer order creation against archived customers and archived products.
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
    SELECT x.product_id,x.quantity
    FROM jsonb_to_recordset(p_items) AS x(product_id uuid,quantity integer)
  LOOP
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity<1 OR v_quantity>999 THEN
      RAISE EXCEPTION 'Invalid product or quantity';
    END IF;

    SELECT p.name,p.price,p.stock
    INTO v_product_name,v_product_price,v_product_stock
    FROM public.acb_products p
    WHERE p.id=v_product_id AND p.active=true AND p.archived_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'A selected product is no longer available';
    END IF;
    IF v_product_stock<v_quantity THEN
      RAISE EXCEPTION 'Insufficient stock for product: %',v_product_name;
    END IF;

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
