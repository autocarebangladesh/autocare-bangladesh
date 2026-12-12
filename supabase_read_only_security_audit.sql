-- AutoCare Bangladesh: read-only RLS and privilege audit
-- This script DOES NOT change data, policies, grants, or functions.
-- Run in Supabase SQL Editor and review all three result sets.

-- 1) Every public table: RLS enabled/forced status and policy count.
SELECT
  n.nspname AS schema_name,
  c.relname AS table_name,
  c.relrowsecurity AS rls_enabled,
  c.relforcerowsecurity AS rls_forced,
  count(p.policyname)::integer AS policy_count
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN pg_policies p
  ON p.schemaname = n.nspname AND p.tablename = c.relname
WHERE n.nspname = 'public'
  AND c.relkind IN ('r','p')
  AND NOT c.relispartition
GROUP BY n.nspname,c.relname,c.relrowsecurity,c.relforcerowsecurity
ORDER BY c.relname;

-- 2) Exact policies, including roles, commands, USING and WITH CHECK.
SELECT
  schemaname, tablename, policyname, permissive, roles,
  cmd, qual AS using_expression, with_check
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, policyname;

-- 3) Public table privileges granted to anon/authenticated.
SELECT
  table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, grantee, privilege_type;

-- 4) SECURITY DEFINER functions and execute grants (review for exposed RPCs).
SELECT
  n.nspname AS schema_name,
  p.proname AS function_name,
  pg_get_function_identity_arguments(p.oid) AS arguments,
  p.prosecdef AS security_definer,
  p.proconfig AS function_settings,
  has_function_privilege('anon',p.oid,'EXECUTE') AS anon_can_execute,
  has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_can_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public'
  AND p.prosecdef
ORDER BY p.proname, arguments;
