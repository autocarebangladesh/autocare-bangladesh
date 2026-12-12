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
