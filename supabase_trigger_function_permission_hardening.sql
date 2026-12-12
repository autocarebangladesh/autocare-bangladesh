-- AutoCare Bangladesh: Restrict direct execution of trigger-only SECURITY DEFINER functions
-- Safe, targeted permission hardening. Does not drop or recreate functions/triggers.
-- Existing table/event triggers continue to invoke their trigger functions.

BEGIN;

REVOKE EXECUTE ON FUNCTION public.acb_create_delivery_job_for_order()
  FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.rls_auto_enable()
  FROM PUBLIC, anon, authenticated;

COMMIT;

-- Verification: both should be false for anon/authenticated.
SELECT
  p.proname AS function_name,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
  has_function_privilege('postgres', p.oid, 'EXECUTE') AS postgres_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN (
    'acb_create_delivery_job_for_order',
    'rls_auto_enable'
  )
ORDER BY p.proname;

-- Trigger integrity check: these should still be present.
SELECT
  'table_trigger' AS trigger_type,
  t.tgname AS trigger_name,
  c.relname AS attached_to,
  p.proname AS function_name,
  t.tgenabled AS enabled_status
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_proc p ON p.oid = t.tgfoid
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'acb_create_delivery_job_for_order'
  AND NOT t.tgisinternal;

SELECT
  'event_trigger' AS trigger_type,
  e.evtname AS trigger_name,
  e.evtevent AS event_name,
  e.evtenabled AS enabled_status,
  p.proname AS function_name
FROM pg_event_trigger e
JOIN pg_proc p ON p.oid = e.evtfoid
WHERE p.proname = 'rls_auto_enable';
