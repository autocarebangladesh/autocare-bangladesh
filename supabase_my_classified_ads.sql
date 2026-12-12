-- AutoCare Bangladesh: personal classified-ad management
-- Users can view and withdraw only their own classified ads.

CREATE OR REPLACE FUNCTION public.acb_list_my_classified_ads()
RETURNS TABLE (
  id uuid,
  name text,
  category text,
  price numeric,
  district text,
  listing_type text,
  active boolean,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid
      AND p.role IN ('customer','seller','garage')
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active account login required';
  END IF;

  RETURN QUERY
  SELECT p.id,p.name,p.category,p.price,p.district,p.listing_type,
         p.active,p.created_at
  FROM public.acb_products p
  WHERE p.seller_user_id = v_uid
    AND p.archived_at IS NULL
    AND p.contact_phone <> ''
  ORDER BY p.created_at DESC
  LIMIT 100;
END;
$function$;

CREATE OR REPLACE FUNCTION public.acb_withdraw_my_classified_ad(p_id uuid)
RETURNS void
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
      AND p.role IN ('customer','seller','garage')
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active account login required';
  END IF;

  UPDATE public.acb_products
  SET active = false, archived_at = now()
  WHERE id = p_id
    AND seller_user_id = v_uid
    AND contact_phone <> ''
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Advertisement not found or not owned by you';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.acb_list_my_classified_ads() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.acb_withdraw_my_classified_ad(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.acb_list_my_classified_ads() TO authenticated;
GRANT EXECUTE ON FUNCTION public.acb_withdraw_my_classified_ad(uuid) TO authenticated;
