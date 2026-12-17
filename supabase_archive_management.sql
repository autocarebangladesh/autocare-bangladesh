-- AutoCare Bangladesh: safe archive and restore for Super Admin
-- This migration never deletes customer, seller, garage, product, order or payment data.

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.sellers ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_garage_applications ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_garage_bookings ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_products ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_orders ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_payments ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_delivery_jobs ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_commission_rules ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.acb_staff_permissions ADD COLUMN IF NOT EXISTS archived_at timestamptz;

CREATE OR REPLACE FUNCTION public.admin_list_archive_records(
  p_entity text,
  p_include_archived boolean DEFAULT true
)
RETURNS TABLE(record_id uuid, label text, details text, record_status text, archived_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_entity = 'garage_bookings' THEN
    RETURN QUERY SELECT b.id, coalesce(g.garage_name,'Garage booking'),
      concat_ws(' | ',b.service_type,b.customer_phone,b.requested_date::text),
      b.status::text,b.archived_at
      FROM public.acb_garage_bookings b
      LEFT JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
      WHERE (p_include_archived OR b.archived_at IS NULL)
      ORDER BY b.created_at DESC;
  ELSIF p_entity = 'customers' THEN
    RETURN QUERY SELECT p.id, coalesce(p.role::text,'customer'), p.id::text, p.role::text, p.archived_at
      FROM public.profiles p
      WHERE p.role = 'customer' AND (p_include_archived OR p.archived_at IS NULL)
      ORDER BY p.id;
  ELSIF p_entity = 'sellers' THEN
    RETURN QUERY SELECT s.id, coalesce(s.shop_name,''), concat_ws(' | ',s.owner_name,s.phone,s.district), s.status, s.archived_at
      FROM public.sellers s WHERE (p_include_archived OR s.archived_at IS NULL) ORDER BY s.id;
  ELSIF p_entity = 'garages' THEN
    RETURN QUERY SELECT g.id, coalesce(g.garage_name,''), concat_ws(' | ',g.owner_name,g.phone,g.district), g.status, g.archived_at
      FROM public.acb_garage_applications g WHERE (p_include_archived OR g.archived_at IS NULL) ORDER BY g.created_at DESC;
  ELSIF p_entity = 'products' THEN
    RETURN QUERY SELECT p.id, p.name, concat_ws(' | ',p.category,p.price::text,'Stock: '||p.stock::text), p.active::text, p.archived_at
      FROM public.acb_products p WHERE (p_include_archived OR p.archived_at IS NULL) ORDER BY p.created_at DESC;
  ELSIF p_entity = 'orders' THEN
    RETURN QUERY SELECT o.id, coalesce(nullif(o.customer_name,''),o.id::text), concat_ws(' | ',o.customer_phone,o.total_amount::text), o.status, o.archived_at
      FROM public.acb_orders o WHERE (p_include_archived OR o.archived_at IS NULL) ORDER BY o.created_at DESC;
  ELSIF p_entity = 'payments' THEN
    RETURN QUERY SELECT p.id, p.id::text, concat_ws(' | ',p.order_id::text,p.amount::text,p.method), p.status, p.archived_at
      FROM public.acb_payments p WHERE (p_include_archived OR p.archived_at IS NULL) ORDER BY p.created_at DESC;
  ELSIF p_entity = 'delivery' THEN
    RETURN QUERY SELECT d.id, d.id::text, concat_ws(' | ',d.order_id::text,d.delivery_method), d.status, d.archived_at
      FROM public.acb_delivery_jobs d WHERE (p_include_archived OR d.archived_at IS NULL) ORDER BY d.created_at DESC;
  ELSIF p_entity = 'commission' THEN
    RETURN QUERY SELECT c.id, c.role, c.rate_percent::text || '%', c.active::text, c.archived_at
      FROM public.acb_commission_rules c WHERE (p_include_archived OR c.archived_at IS NULL) ORDER BY c.role;
  ELSIF p_entity = 'staff' THEN
    RETURN QUERY SELECT s.user_id, s.user_id::text, concat_ws(' | ', 'Products: '||s.can_manage_products::text, 'Orders: '||s.can_manage_orders::text, 'Delivery: '||s.can_manage_delivery::text), s.active::text, s.archived_at
      FROM public.acb_staff_permissions s WHERE (p_include_archived OR s.archived_at IS NULL) ORDER BY s.created_at DESC;
  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_archive(
  p_entity text,
  p_id uuid,
  p_archive boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count integer;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_entity = 'garage_bookings' THEN
    UPDATE public.acb_garage_bookings
      SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
      WHERE id = p_id;
  ELSIF p_entity = 'customers' THEN
    IF EXISTS (SELECT 1 FROM public.profiles WHERE id=p_id AND role='super_admin') THEN
      RAISE EXCEPTION 'Super Admin account cannot be archived';
    END IF;
    UPDATE public.profiles SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
      WHERE id=p_id AND role='customer';
  ELSIF p_entity = 'sellers' THEN
    UPDATE public.sellers SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'garages' THEN
    UPDATE public.acb_garage_applications SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'products' THEN
    UPDATE public.acb_products SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'orders' THEN
    UPDATE public.acb_orders SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'payments' THEN
    UPDATE public.acb_payments SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'delivery' THEN
    UPDATE public.acb_delivery_jobs SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'commission' THEN
    UPDATE public.acb_commission_rules SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity = 'staff' THEN
    UPDATE public.acb_staff_permissions SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END WHERE user_id=p_id;
  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count = 0 THEN RAISE EXCEPTION 'Record not found or not permitted'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_archive_records(text,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_archive(text,uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_archive_records(text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_archive(text,uuid,boolean) TO authenticated;

-- Archived products disappear from the public catalogue but remain in the database.
CREATE OR REPLACE FUNCTION public.public_list_marketplace_products()
RETURNS TABLE (id uuid, name text, category text, price numeric, stock integer, image_url text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p.id, p.name, p.category, p.price, p.stock, p.image_url
  FROM public.acb_products p
  WHERE p.active = true
    AND p.archived_at IS NULL
    AND (
      p.seller_user_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.profiles profile
        WHERE profile.id = p.seller_user_id
          AND profile.role = 'seller'
          AND profile.archived_at IS NULL
      )
    )
  ORDER BY p.created_at DESC;
$$;
REVOKE ALL ON FUNCTION public.public_list_marketplace_products() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_marketplace_products() TO anon, authenticated;

-- Block order placement by archived customers and prevent ordering archived products.
CREATE OR REPLACE FUNCTION public.submit_customer_order(
  p_customer_name text, p_phone text, p_address text, p_note text, p_items jsonb
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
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
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Customer login required'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id=v_user_id AND role='customer' AND archived_at IS NULL) THEN
    RAISE EXCEPTION 'Active Customer account required';
  END IF;
  IF coalesce(trim(p_customer_name),'')='' OR coalesce(trim(p_phone),'')='' OR coalesce(trim(p_address),'')='' THEN
    RAISE EXCEPTION 'Name, phone and delivery address are required';
  END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items)<1 OR jsonb_array_length(p_items)>30 THEN
    RAISE EXCEPTION 'Select between 1 and 30 products';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_to_recordset(p_items) AS x(product_id uuid,quantity integer) GROUP BY product_id HAVING count(*)>1) THEN
    RAISE EXCEPTION 'Duplicate product in order';
  END IF;
  INSERT INTO public.acb_orders(customer_id,total_amount,status,customer_name,customer_phone,delivery_address,customer_note)
  VALUES(v_user_id,0,'pending',trim(p_customer_name),trim(p_phone),trim(p_address),left(coalesce(trim(p_note),''),1000)) RETURNING id INTO v_order_id;
  FOR v_product_id,v_quantity IN SELECT x.product_id,x.quantity FROM jsonb_to_recordset(p_items) AS x(product_id uuid,quantity integer)
  LOOP
    IF v_product_id IS NULL OR v_quantity IS NULL OR v_quantity<1 OR v_quantity>999 THEN RAISE EXCEPTION 'Invalid product or quantity'; END IF;
    SELECT p.name,p.price,p.stock INTO v_product_name,v_product_price,v_product_stock
    FROM public.acb_products p WHERE p.id=v_product_id AND p.active=true AND p.archived_at IS NULL FOR UPDATE;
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
REVOKE ALL ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_order(text,text,text,text,jsonb) TO authenticated;
