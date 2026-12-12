-- AutoCare Bangladesh: read-only review of the five non-trigger SECURITY DEFINER
-- functions that appeared in the anon EXECUTE audit.
-- This script makes NO changes to functions, grants, policies, or data.
-- Review definitions before deciding which public RPCs should remain exposed.

SELECT
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS arguments,
  pg_get_userbyid(p.proowner) AS function_owner,
  p.prosecdef AS security_definer,
  p.proconfig AS function_settings,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
  CASE
    WHEN p.proconfig IS NULL THEN 'NO FUNCTION-LEVEL SETTINGS'
    WHEN EXISTS (
      SELECT 1
      FROM unnest(p.proconfig) AS setting
      WHERE setting LIKE 'search_path=%'
    ) THEN 'SEARCH_PATH SET'
    ELSE 'SEARCH_PATH NOT EXPLICITLY SET'
  END AS search_path_review,
  pg_get_functiondef(p.oid) AS function_definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.prosecdef
  AND p.proname IN (
    'acb_get_public_vehicle_catalog',
    'handle_new_user',
    'public_list_approved_garages',
    'public_list_classified_ads',
    'public_list_marketplace_products'
  )
ORDER BY p.proname, pg_get_function_identity_arguments(p.oid);

-- Check whether handle_new_user is attached to an auth trigger.
SELECT
  t.tgname AS trigger_name,
  n.nspname AS table_schema,
  c.relname AS table_name,
  p.proname AS function_name,
  t.tgenabled AS enabled_status,
  pg_get_triggerdef(t.oid) AS trigger_definition
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_proc p ON p.oid = t.tgfoid
WHERE p.proname = 'handle_new_user'
  AND NOT t.tgisinternal;
