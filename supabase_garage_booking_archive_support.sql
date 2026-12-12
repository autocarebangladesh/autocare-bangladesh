-- AutoCare Bangladesh: safe archive and restore for individual garage bookings.
-- Existing booking history is preserved; archived bookings are hidden from customer and garage workspaces.

ALTER TABLE public.acb_garage_bookings
  ADD COLUMN IF NOT EXISTS archived_at timestamptz;

CREATE INDEX IF NOT EXISTS acb_garage_bookings_archived_created_idx
  ON public.acb_garage_bookings(archived_at, created_at DESC);

CREATE OR REPLACE FUNCTION public.customer_list_my_garage_bookings()
RETURNS TABLE (
  booking_id uuid, garage_name text, district text, service_type text,
  vehicle_info text, requested_date date, status text, admin_note text,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='customer' AND p.archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Active Customer login required'; END IF;

  RETURN QUERY
  SELECT b.id,g.garage_name,g.district,b.service_type,b.vehicle_info,
         b.requested_date,b.status,b.admin_note,b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  WHERE b.customer_id=v_uid AND b.archived_at IS NULL
  ORDER BY b.created_at DESC LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.garage_list_my_bookings()
RETURNS TABLE (
  booking_id uuid, service_type text, vehicle_info text, customer_phone text,
  requested_date date, customer_note text, status text, created_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='garage' AND p.archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Active Garage login required'; END IF;

  RETURN QUERY
  SELECT b.id,b.service_type,b.vehicle_info,b.customer_phone,
         b.requested_date,b.customer_note,b.status,b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  WHERE g.user_id=v_uid AND g.status='approved'
    AND g.archived_at IS NULL AND b.archived_at IS NULL
  ORDER BY b.created_at DESC LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION public.garage_set_my_booking_status(
  p_booking_id uuid, p_status text
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid(); v_current_status text;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='garage' AND p.archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Active Garage login required'; END IF;
  IF p_status IS NULL OR p_status NOT IN ('accepted','rejected','in_progress','completed') THEN
    RAISE EXCEPTION 'Invalid booking status';
  END IF;

  SELECT b.status INTO v_current_status
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  WHERE b.id=p_booking_id AND b.archived_at IS NULL
    AND g.user_id=v_uid AND g.status='approved' AND g.archived_at IS NULL
  FOR UPDATE OF b;
  IF NOT FOUND THEN RAISE EXCEPTION 'Active booking not found for this garage'; END IF;

  IF NOT (
    (v_current_status='pending' AND p_status IN ('accepted','rejected'))
    OR (v_current_status='accepted' AND p_status IN ('in_progress','completed'))
    OR (v_current_status='in_progress' AND p_status='completed')
  ) THEN RAISE EXCEPTION 'This status change is not allowed'; END IF;

  UPDATE public.acb_garage_bookings SET status=p_status
  WHERE id=p_booking_id AND archived_at IS NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_garage_bookings()
RETURNS TABLE (
  id uuid, customer_id uuid, garage_name text, garage_district text,
  service_type text, vehicle_info text, customer_phone text,
  requested_date date, customer_note text, status text, admin_note text,
  created_at timestamptz
)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY
  SELECT b.id,b.customer_id,g.garage_name,g.district,b.service_type,
         b.vehicle_info,b.customer_phone,b.requested_date,b.customer_note,
         b.status,b.admin_note,b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  WHERE b.archived_at IS NULL
  ORDER BY b.created_at DESC LIMIT 500;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_garage_booking_status(
  p_id uuid, p_status text, p_admin_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_status IS NULL OR p_status NOT IN ('pending','accepted','in_progress','completed','cancelled','rejected') THEN
    RAISE EXCEPTION 'Invalid booking status';
  END IF;
  UPDATE public.acb_garage_bookings
  SET status=p_status, admin_note=coalesce(left(trim(p_admin_note),500),'')
  WHERE id=p_id AND archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Active garage booking not found'; END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_archive_records(
  p_entity text, p_include_archived boolean DEFAULT true
)
RETURNS TABLE(record_id uuid, label text, details text, record_status text, archived_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_entity='garage_bookings' THEN
    RETURN QUERY SELECT b.id,coalesce(g.garage_name,'Garage booking'),
      concat_ws(' | ',b.service_type,b.customer_phone,b.requested_date::text),
      b.status::text,b.archived_at
      FROM public.acb_garage_bookings b
      LEFT JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
      WHERE (p_include_archived OR b.archived_at IS NULL)
      ORDER BY b.created_at DESC;
  ELSIF p_entity='customers' THEN
    RETURN QUERY SELECT p.id,coalesce(p.role::text,'customer'),p.id::text,p.role::text,p.archived_at
      FROM public.profiles p WHERE p.role='customer' AND (p_include_archived OR p.archived_at IS NULL) ORDER BY p.id;
  ELSIF p_entity='sellers' THEN
    RETURN QUERY SELECT s.id,coalesce(s.shop_name,''),concat_ws(' | ',s.owner_name,s.phone,s.district),s.status,s.archived_at
      FROM public.sellers s WHERE (p_include_archived OR s.archived_at IS NULL) ORDER BY s.id;
  ELSIF p_entity='garages' THEN
    RETURN QUERY SELECT g.id,coalesce(g.garage_name,''),concat_ws(' | ',g.owner_name,g.phone,g.district),g.status,g.archived_at
      FROM public.acb_garage_applications g WHERE (p_include_archived OR g.archived_at IS NULL) ORDER BY g.created_at DESC;
  ELSIF p_entity='products' THEN
    RETURN QUERY SELECT p.id,p.name,concat_ws(' | ',p.category,p.price::text,'Stock: '||p.stock::text),p.active::text,p.archived_at
      FROM public.acb_products p WHERE (p_include_archived OR p.archived_at IS NULL) ORDER BY p.created_at DESC;
  ELSIF p_entity='orders' THEN
    RETURN QUERY SELECT o.id,coalesce(nullif(o.customer_name,''),o.id::text),concat_ws(' | ',o.customer_phone,o.total_amount::text),o.status,o.archived_at
      FROM public.acb_orders o WHERE (p_include_archived OR o.archived_at IS NULL) ORDER BY o.created_at DESC;
  ELSIF p_entity='payments' THEN
    RETURN QUERY SELECT p.id,p.id::text,concat_ws(' | ',p.order_id::text,p.amount::text,p.method),p.status,p.archived_at
      FROM public.acb_payments p WHERE (p_include_archived OR p.archived_at IS NULL) ORDER BY p.created_at DESC;
  ELSIF p_entity='delivery' THEN
    RETURN QUERY SELECT d.id,d.id::text,concat_ws(' | ',d.order_id::text,d.delivery_method),d.status,d.archived_at
      FROM public.acb_delivery_jobs d WHERE (p_include_archived OR d.archived_at IS NULL) ORDER BY d.created_at DESC;
  ELSIF p_entity='commission' THEN
    RETURN QUERY SELECT c.id,c.role,c.rate_percent::text||'%',c.active::text,c.archived_at
      FROM public.acb_commission_rules c WHERE (p_include_archived OR c.archived_at IS NULL) ORDER BY c.role;
  ELSIF p_entity='staff' THEN
    RETURN QUERY SELECT s.user_id,s.user_id::text,concat_ws(' | ','Products: '||s.can_manage_products::text,'Orders: '||s.can_manage_orders::text,'Delivery: '||s.can_manage_delivery::text),s.active::text,s.archived_at
      FROM public.acb_staff_permissions s WHERE (p_include_archived OR s.archived_at IS NULL) ORDER BY s.created_at DESC;
  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_archive(
  p_entity text,p_id uuid,p_archive boolean
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_count integer;
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_entity='garage_bookings' THEN
    UPDATE public.acb_garage_bookings SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='customers' THEN
    IF EXISTS(SELECT 1 FROM public.profiles WHERE id=p_id AND role='super_admin') THEN RAISE EXCEPTION 'Super Admin account cannot be archived'; END IF;
    UPDATE public.profiles SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id AND role='customer';
  ELSIF p_entity='sellers' THEN
    UPDATE public.sellers SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='garages' THEN
    UPDATE public.acb_garage_applications SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='products' THEN
    UPDATE public.acb_products SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='orders' THEN
    UPDATE public.acb_orders SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='payments' THEN
    UPDATE public.acb_payments SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='delivery' THEN
    UPDATE public.acb_delivery_jobs SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='commission' THEN
    UPDATE public.acb_commission_rules SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='staff' THEN
    UPDATE public.acb_staff_permissions SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE user_id=p_id;
  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count=0 THEN RAISE EXCEPTION 'Record not found or not permitted'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.customer_list_my_garage_bookings() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.garage_list_my_bookings() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.garage_set_my_booking_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_list_garage_bookings() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_booking_status(uuid,text,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_list_archive_records(text,boolean) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_archive(text,uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.customer_list_my_garage_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.garage_list_my_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.garage_set_my_booking_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_garage_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_booking_status(uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_archive_records(text,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_archive(text,uuid,boolean) TO authenticated;
