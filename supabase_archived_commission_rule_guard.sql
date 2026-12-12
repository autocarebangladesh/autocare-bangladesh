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
