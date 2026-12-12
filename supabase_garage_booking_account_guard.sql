-- AutoCare Bangladesh: block archived Garage accounts from service-booking access.
-- Existing bookings are preserved; only account access and status changes are guarded.

CREATE OR REPLACE FUNCTION public.garage_list_my_bookings()
RETURNS TABLE (
  booking_id uuid,
  service_type text,
  vehicle_info text,
  customer_phone text,
  requested_date date,
  customer_note text,
  status text,
  created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid
      AND p.role = 'garage'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Garage login required';
  END IF;

  RETURN QUERY
  SELECT b.id, b.service_type, b.vehicle_info, b.customer_phone,
         b.requested_date, b.customer_note, b.status, b.created_at
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g
    ON g.id = b.garage_application_id
  WHERE g.user_id = v_uid
    AND g.status = 'approved'
    AND g.archived_at IS NULL
  ORDER BY b.created_at DESC
  LIMIT 200;
END;
$function$;

CREATE OR REPLACE FUNCTION public.garage_set_my_booking_status(
  p_booking_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_current_status text;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid
      AND p.role = 'garage'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Garage login required';
  END IF;

  IF p_status IS NULL OR p_status NOT IN ('accepted','rejected','in_progress','completed') THEN
    RAISE EXCEPTION 'Invalid booking status';
  END IF;

  SELECT b.status INTO v_current_status
  FROM public.acb_garage_bookings b
  JOIN public.acb_garage_applications g
    ON g.id = b.garage_application_id
  WHERE b.id = p_booking_id
    AND g.user_id = v_uid
    AND g.status = 'approved'
    AND g.archived_at IS NULL
  FOR UPDATE OF b;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Booking not found for this active garage';
  END IF;

  IF NOT (
    (v_current_status = 'pending' AND p_status IN ('accepted','rejected'))
    OR (v_current_status = 'accepted' AND p_status IN ('in_progress','completed'))
    OR (v_current_status = 'in_progress' AND p_status = 'completed')
  ) THEN
    RAISE EXCEPTION 'This status change is not allowed';
  END IF;

  UPDATE public.acb_garage_bookings
  SET status = p_status
  WHERE id = p_booking_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.garage_list_my_bookings() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.garage_set_my_booking_status(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.garage_list_my_bookings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.garage_set_my_booking_status(uuid,text) TO authenticated;
