-- AutoCare Bangladesh: Security & Account Safeguards
-- Run once in Supabase SQL Editor after the Order/Payment/Delivery bundle.
-- These replacements enforce active account, archive, staff status and ownership checks.
-- No user, order, payment, delivery or product records are deleted.


-- SECURITY SECTION 1: supabase_super_admin_active_account_guard.sql
-- AutoCare Bangladesh: require an active, non-archived Super Admin for every protected admin RPC.
-- Existing records and permissions are preserved.

CREATE OR REPLACE FUNCTION public.acb_require_super_admin()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'super_admin'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Super Admin access required';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_require_super_admin() FROM PUBLIC, anon, authenticated;


-- SECURITY SECTION 2: supabase_active_customer_checkout_payment_guard.sql
-- AutoCare Bangladesh: active-customer checkout and payment guards
-- Additive safety migration. Does not delete or rewrite existing records.
-- Run this whole file in Supabase SQL Editor.

CREATE OR REPLACE FUNCTION public.acb_guard_customer_order_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NEW.customer_id IS DISTINCT FROM auth.uid()
     OR NOT EXISTS (
       SELECT 1 FROM public.profiles p
       WHERE p.id = auth.uid()
         AND p.role = 'customer'
         AND p.archived_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Active Customer account required to place an order';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.acb_guard_customer_order_item_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.acb_orders o
    JOIN public.profiles p ON p.id = o.customer_id
    WHERE o.id = NEW.order_id
      AND o.customer_id = auth.uid()
      AND o.archived_at IS NULL
      AND p.role = 'customer'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active customer order required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.acb_products p
    WHERE p.id = NEW.product_id
      AND p.active = true
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Product is not available for ordering';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.acb_guard_customer_payment_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT EXISTS (
       SELECT 1
       FROM public.acb_orders o
       JOIN public.profiles p ON p.id = o.customer_id
       WHERE o.id = NEW.order_id
         AND o.customer_id = auth.uid()
         AND o.archived_at IS NULL
         AND o.status <> 'cancelled'
         AND p.role = 'customer'
         AND p.archived_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Active customer and non-archived order required for payment';
  END IF;
  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_order_guard'
      AND tgrelid = 'public.acb_orders'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_order_guard
    BEFORE INSERT ON public.acb_orders
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_order_insert();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_order_item_guard'
      AND tgrelid = 'public.acb_order_items'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_order_item_guard
    BEFORE INSERT ON public.acb_order_items
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_order_item_insert();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_payment_guard'
      AND tgrelid = 'public.acb_payments'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_payment_guard
    BEFORE INSERT ON public.acb_payments
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_payment_insert();
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_guard_customer_order_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.acb_guard_customer_order_item_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.acb_guard_customer_payment_insert() FROM PUBLIC, anon, authenticated;


-- SECURITY SECTION 3: supabase_staff_status_transition_rules.sql
-- AutoCare Bangladesh: enforce safe Staff Admin status transitions.
-- Additive function replacement only; no tables or existing records are deleted.

CREATE OR REPLACE FUNCTION public.staff_set_order_status(p_order_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_old_status text;
BEGIN
  IF NOT public.acb_staff_has_permission('orders') THEN
    RAISE EXCEPTION 'Staff order permission required';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('confirmed','processing','shipped') THEN
    RAISE EXCEPTION 'Staff may only set confirmed, processing or shipped status';
  END IF;

  SELECT o.status INTO v_old_status
  FROM public.acb_orders o
  WHERE o.id = p_order_id
    AND o.archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active order not found';
  END IF;

  IF v_old_status = p_status THEN
    RETURN;
  END IF;

  IF NOT (
    (v_old_status = 'pending' AND p_status = 'confirmed')
    OR (v_old_status = 'confirmed' AND p_status = 'processing')
    OR (v_old_status = 'processing' AND p_status = 'shipped')
  ) THEN
    RAISE EXCEPTION 'Invalid staff order status transition';
  END IF;

  UPDATE public.acb_orders
  SET status = p_status
  WHERE id = p_order_id;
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
  WHERE d.id = p_id
    AND d.archived_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active delivery job not found';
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
      tracking_note = coalesce(p_note,'')
  WHERE id = p_id;
END;
$$;

REVOKE ALL ON FUNCTION public.staff_set_order_status(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.staff_set_order_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.staff_set_delivery_details(uuid,text,text,text) TO authenticated;


-- SECURITY SECTION 4: supabase_staff_delivery_archive_order_guard.sql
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


-- SECURITY SECTION 5: supabase_public_product_visibility_guard.sql
-- AutoCare Bangladesh: public marketplace catalogue visibility guard
-- Additive replacement. Keeps existing catalogue fields and preserves all records.
-- Archived products and products owned by archived/non-seller accounts are not public.

CREATE OR REPLACE FUNCTION public.public_list_marketplace_products()
RETURNS TABLE (
  id uuid,
  name text,
  category text,
  price numeric,
  stock integer,
  image_url text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT p.id, p.name, p.category, p.price, p.stock, p.image_url
  FROM public.acb_products AS p
  WHERE p.active = true
    AND p.archived_at IS NULL
    AND (
      p.seller_user_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.profiles AS profile
        WHERE profile.id = p.seller_user_id
          AND profile.role = 'seller'
          AND profile.archived_at IS NULL
      )
    )
  ORDER BY p.created_at DESC;
$function$;

REVOKE ALL ON FUNCTION public.public_list_marketplace_products() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_marketplace_products() TO anon, authenticated;


-- SECURITY SECTION 6: supabase_archived_application_approval_guard.sql
-- AutoCare Bangladesh: block approval/rejection changes on archived Seller/Garage applications.
-- Existing records are preserved; archived applications must be restored first.

CREATE OR REPLACE FUNCTION public.admin_set_seller_status_v2(
  p_seller_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Invalid seller status';
  END IF;

  UPDATE public.sellers
  SET status = p_status
  WHERE id = p_seller_id
    AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Seller application not found; restore archived record first';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles
    SET role = 'seller', archived_at = NULL
    WHERE id = v_user_id;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_garage_status(
  p_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_status NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Invalid garage status';
  END IF;

  UPDATE public.acb_garage_applications
  SET status = p_status
  WHERE id = p_id
    AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Garage application not found; restore archived record first';
  END IF;

  IF p_status = 'approved' THEN
    UPDATE public.profiles
    SET role = 'garage', archived_at = NULL
    WHERE id = v_user_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_seller_status_v2(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_status_v2(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_status(uuid,text) TO authenticated;


-- SECURITY SECTION 7: supabase_archived_listing_approval_guard.sql
-- AutoCare Bangladesh: block approval changes on archived ads and seller products.
-- Archived listings remain stored and must be restored before status changes.

CREATE OR REPLACE FUNCTION public.admin_set_classified_status(
  p_id uuid,
  p_active boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_id
    AND contact_phone <> ''
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active advertisement not found; restore archived record first';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_marketplace_product_status(
  p_product_id uuid,
  p_active boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_product_id
    AND seller_user_id IS NOT NULL
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active seller product not found; restore archived record first';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_classified_status(uuid,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_marketplace_product_status(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_classified_status(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_marketplace_product_status(uuid,boolean) TO authenticated;


-- SECURITY SECTION 8: supabase_archived_commission_rule_guard.sql
-- AutoCare Bangladesh: prevent editing archived commission rules through the normal settings RPC.
-- Archived rules must be restored from Archive Management before they can be changed.

CREATE OR REPLACE FUNCTION public.admin_set_commission(
  p_role text,
  p_rate numeric,
  p_active boolean DEFAULT true
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_role IS NULL OR trim(p_role) = '' THEN
    RAISE EXCEPTION 'Commission role is required';
  END IF;

  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 100 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 100';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.acb_commission_rules r
    WHERE r.role = trim(p_role)
      AND r.archived_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'This commission rule is archived; restore it first';
  END IF;

  INSERT INTO public.acb_commission_rules(role, rate_percent, active)
  VALUES (trim(p_role), p_rate, coalesce(p_active, true))
  ON CONFLICT (role) DO UPDATE
    SET rate_percent = EXCLUDED.rate_percent,
        active = EXCLUDED.active,
        updated_at = now()
    WHERE public.acb_commission_rules.archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_commission(text,numeric,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_commission(text,numeric,boolean) TO authenticated;


-- SECURITY SECTION 9: supabase_staff_role_revoke_active_guard.sql
-- AutoCare Bangladesh: restrict Staff Admin revocation to active, non-archived staff.
-- Existing users and permission records are preserved.

CREATE OR REPLACE FUNCTION public.admin_revoke_staff_admin(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_user_id IS NULL OR p_user_id = auth.uid() THEN
    RAISE EXCEPTION 'Invalid Staff Admin account';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id AND role = 'super_admin'
  ) THEN
    RAISE EXCEPTION 'Super Admin account cannot be changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = p_user_id
      AND role = 'staff_admin'
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.acb_staff_permissions
    WHERE user_id = p_user_id
      AND archived_at IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Staff permission is archived; restore it before changing the role';
  END IF;

  UPDATE public.profiles
  SET role = 'customer'
  WHERE id = p_user_id
    AND role = 'staff_admin'
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;

  UPDATE public.acb_staff_permissions
  SET active = false
  WHERE user_id = p_user_id
    AND archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_revoke_staff_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revoke_staff_admin(uuid) TO authenticated;


-- SECURITY SECTION 10: supabase_seller_delivery_archive_guard.sql
-- AutoCare Bangladesh: strengthen seller delivery tracking against archived orders.
-- Replaces existing seller delivery RPCs without deleting or changing stored records.

CREATE OR REPLACE FUNCTION public.seller_list_my_delivery_jobs()
RETURNS TABLE (
  delivery_id uuid,
  order_id uuid,
  delivery_status text,
  tracking_note text,
  customer_name text,
  customer_phone text,
  delivery_address text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  SELECT DISTINCT d.id, d.order_id, d.status, d.tracking_note,
         o.customer_name, o.customer_phone, o.delivery_address, d.created_at
  FROM public.acb_delivery_jobs d
  JOIN public.acb_orders o ON o.id = d.order_id
  JOIN public.acb_order_items oi ON oi.order_id = o.id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
    AND d.archived_at IS NULL
    AND d.delivery_method = 'seller'
  ORDER BY d.created_at DESC
  LIMIT 200;
END;
$$;

CREATE OR REPLACE FUNCTION public.seller_update_my_delivery(
  p_delivery_id uuid,
  p_status text,
  p_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_current_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('assigned','picked_up','in_transit','delivered','failed') THEN
    RAISE EXCEPTION 'Invalid delivery status';
  END IF;

  SELECT d.status INTO v_current_status
  FROM public.acb_delivery_jobs d
  JOIN public.acb_orders o ON o.id = d.order_id
  JOIN public.acb_order_items oi ON oi.order_id = d.order_id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE d.id = p_delivery_id
    AND d.delivery_method = 'seller'
    AND d.archived_at IS NULL
    AND o.archived_at IS NULL
    AND p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
  FOR UPDATE OF d;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active seller delivery job not found';
  END IF;

  IF NOT (
    (v_current_status = 'pending' AND p_status = 'assigned') OR
    (v_current_status = 'assigned' AND p_status IN ('picked_up','failed')) OR
    (v_current_status = 'picked_up' AND p_status IN ('in_transit','failed')) OR
    (v_current_status = 'in_transit' AND p_status IN ('delivered','failed'))
  ) THEN
    RAISE EXCEPTION 'Invalid delivery status transition';
  END IF;

  UPDATE public.acb_delivery_jobs
  SET status = p_status,
      tracking_note = coalesce(left(trim(p_note), 500), '')
  WHERE id = p_delivery_id
    AND archived_at IS NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_list_my_delivery_jobs() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.seller_update_my_delivery(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_list_my_delivery_jobs() TO authenticated;
GRANT EXECUTE ON FUNCTION public.seller_update_my_delivery(uuid,text,text) TO authenticated;


-- SECURITY SECTION 11: Six-module Staff permissions with archive protection
-- Staff permission management: include payment capability and block archived records.
CREATE OR REPLACE FUNCTION public.admin_set_staff_permissions(
  p_user_id uuid,p_products boolean,p_orders boolean,p_delivery boolean,p_active boolean,p_payments boolean
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_user_id IS NULL OR p_user_id=auth.uid() THEN
    RAISE EXCEPTION 'Invalid Staff Admin account';
  END IF;
  IF EXISTS(SELECT 1 FROM public.profiles WHERE id=p_user_id AND role='super_admin') THEN
    RAISE EXCEPTION 'Super Admin permissions cannot be changed';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=p_user_id AND role='staff_admin' AND archived_at IS NULL) THEN
    RAISE EXCEPTION 'Active Staff Admin account not found';
  END IF;
  IF EXISTS(SELECT 1 FROM public.acb_staff_permissions WHERE user_id=p_user_id AND archived_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Staff permission is archived; restore it first';
  END IF;
  INSERT INTO public.acb_staff_permissions(user_id,can_manage_products,can_manage_orders,can_manage_delivery,can_manage_payments,active)
  VALUES(p_user_id,coalesce(p_products,false),coalesce(p_orders,false),coalesce(p_delivery,false),coalesce(p_payments,false),coalesce(p_active,true))
  ON CONFLICT(user_id) DO UPDATE SET
    can_manage_products=excluded.can_manage_products,
    can_manage_orders=excluded.can_manage_orders,
    can_manage_delivery=excluded.can_manage_delivery,
    can_manage_payments=excluded.can_manage_payments,
    active=excluded.active
  WHERE public.acb_staff_permissions.archived_at IS NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean,boolean) TO authenticated;

