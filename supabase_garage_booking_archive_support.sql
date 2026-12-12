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

  IF p_entity = 'garage_bookings' THEN
    RETURN QUERY
      SELECT b.id, coalesce(g.garage_name,'Garage booking'),
        concat_ws(' | ',b.service_type,b.customer_phone,b.requested_date::text),
        b.status::text,b.archived_at
      FROM public.acb_garage_bookings b
      LEFT JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
      WHERE (p_include_archived OR b.archived_at IS NULL)
      ORDER BY b.created_at DESC;
  ELSE
    RETURN QUERY
      SELECT x.record_id,x.label,x.details,x.record_status,x.archived_at
      FROM public.admin_list_archive_records_legacy(p_entity,p_include_archived) x;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_archive(
  p_entity text, p_id uuid, p_archive boolean
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_count integer;
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_entity='garage_bookings' THEN
    UPDATE public.acb_garage_bookings
    SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count=ROW_COUNT;
    IF v_count=0 THEN RAISE EXCEPTION 'Garage booking not found'; END IF;
    RETURN;
  END IF;
  PERFORM public.admin_set_archive_legacy(p_entity,p_id,p_archive);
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
