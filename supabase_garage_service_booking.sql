-- AutoCare Bangladesh: Garage Service Booking
-- Adds customer-to-approved-garage booking requests; no existing data is deleted.

CREATE TABLE IF NOT EXISTS public.acb_garage_bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  garage_application_id uuid NOT NULL REFERENCES public.acb_garage_applications(id) ON DELETE RESTRICT,
  service_type text NOT NULL,
  vehicle_info text NOT NULL DEFAULT '',
  customer_phone text NOT NULL,
  requested_date date,
  customer_note text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','accepted','in_progress','completed','cancelled','rejected')),
  admin_note text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS acb_garage_bookings_customer_created_idx
  ON public.acb_garage_bookings(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS acb_garage_bookings_garage_created_idx
  ON public.acb_garage_bookings(garage_application_id, created_at DESC);

ALTER TABLE public.acb_garage_bookings ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.public_list_approved_garages()
RETURNS TABLE (
  id uuid, garage_name text, district text, address text,
  phone text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT g.id, g.garage_name, g.district, g.address, g.phone
  FROM public.acb_garage_applications g
  WHERE g.status = 'approved' AND g.archived_at IS NULL
  ORDER BY g.garage_name
  LIMIT 300;
$function$;

CREATE OR REPLACE FUNCTION public.submit_garage_booking(
  p_garage_id uuid,
  p_service_type text,
  p_vehicle_info text,
  p_phone text,
  p_requested_date date DEFAULT NULL,
  p_note text DEFAULT ''
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Customer login required'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='customer' AND p.archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Active Customer account required'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.acb_garage_applications g
    WHERE g.id=p_garage_id AND g.status='approved' AND g.archived_at IS NULL
  ) THEN RAISE EXCEPTION 'Approved garage not found'; END IF;
  IF coalesce(trim(p_service_type),'')='' OR coalesce(trim(p_phone),'')='' THEN
    RAISE EXCEPTION 'Service type and phone are required';
  END IF;
  IF p_requested_date IS NOT NULL AND p_requested_date < CURRENT_DATE THEN
    RAISE EXCEPTION 'Requested date cannot be in the past';
  END IF;

  INSERT INTO public.acb_garage_bookings
    (customer_id,garage_application_id,service_type,vehicle_info,customer_phone,requested_date,customer_note)
  VALUES
    (v_uid,p_garage_id,trim(p_service_type),coalesce(trim(p_vehicle_info),''),trim(p_phone),p_requested_date,coalesce(trim(p_note),'')) 
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_list_my_garage_bookings()
RETURNS TABLE (
  booking_id uuid, garage_name text, district text, service_type text,
  vehicle_info text, requested_date date, status text, admin_note text,
  created_at timestamptz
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
  ) THEN RAISE EXCEPTION 'Active Customer login required'; END IF;

  RETURN QUERY
  SELECT b.id,g.garage_name,g.district,b.service_type,b.vehicle_info,
         b.requested_date,b.status,b.admin_note,b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  WHERE b.customer_id=v_uid
  ORDER BY b.created_at DESC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_garage_bookings()
RETURNS TABLE (
  id uuid, customer_id uuid, garage_name text, garage_district text,
  service_type text, vehicle_info text, customer_phone text,
  requested_date date, customer_note text, status text, admin_note text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY
  SELECT b.id,b.customer_id,g.garage_name,g.district,b.service_type,
         b.vehicle_info,b.customer_phone,b.requested_date,b.customer_note,
         b.status,b.admin_note,b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g ON g.id=b.garage_application_id
  ORDER BY b.created_at DESC
  LIMIT 500;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_garage_booking_status(
  p_id uuid, p_status text, p_admin_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_status NOT IN ('pending','accepted','in_progress','completed','cancelled','rejected') THEN
    RAISE EXCEPTION 'Invalid booking status';
  END IF;
  UPDATE public.acb_garage_bookings
  SET status=p_status,admin_note=coalesce(p_admin_note,'')
  WHERE id=p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garage booking not found'; END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.public_list_approved_garages() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.submit_garage_booking(uuid,text,text,text,date,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.customer_list_my_garage_bookings() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_list_garage_bookings() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_booking_status(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.public_list_approved_garages() TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.submit_garage_booking(uuid,text,text,text,date,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_list_my_garage_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_garage_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_booking_status(uuid,text,text) TO authenticated;
