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
