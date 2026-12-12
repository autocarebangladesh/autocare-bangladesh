-- AutoCare Bangladesh: Super Admin editable app settings
-- Safe additive migration. Existing marketplace data is untouched.

CREATE TABLE IF NOT EXISTS public.acb_app_settings (
  setting_key text PRIMARY KEY,
  setting_value jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid
);

ALTER TABLE public.acb_app_settings ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.acb_get_public_vehicle_catalog()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT setting_value
  FROM public.acb_app_settings
  WHERE setting_key = 'vehicle_catalog'
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.acb_get_public_vehicle_catalog() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.acb_get_public_vehicle_catalog() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_vehicle_catalog()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  PERFORM public.acb_require_super_admin();
  SELECT setting_value INTO v
  FROM public.acb_app_settings
  WHERE setting_key = 'vehicle_catalog';
  RETURN v;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_save_vehicle_catalog(p_catalog jsonb)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  IF jsonb_typeof(p_catalog) <> 'object' OR p_catalog = '{}'::jsonb THEN
    RAISE EXCEPTION 'Vehicle catalog must be a non-empty JSON object';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_each(p_catalog) AS vehicle_type(type_name, brands)
    WHERE trim(vehicle_type.type_name) = ''
       OR jsonb_typeof(vehicle_type.brands) <> 'object'
       OR vehicle_type.brands = '{}'::jsonb
  ) THEN
    RAISE EXCEPTION 'Each vehicle type must contain at least one brand';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_each(p_catalog) AS vehicle_type(type_name, brands),
         jsonb_each(vehicle_type.brands) AS brand(brand_name, models)
    WHERE trim(brand.brand_name) = ''
       OR CASE
            WHEN jsonb_typeof(brand.models) = 'array'
            THEN jsonb_array_length(brand.models) = 0
            ELSE true
          END
  ) THEN
    RAISE EXCEPTION 'Each brand must contain at least one model';
  END IF;

  INSERT INTO public.acb_app_settings(setting_key, setting_value, updated_at, updated_by)
  VALUES ('vehicle_catalog', p_catalog, now(), auth.uid())
  ON CONFLICT (setting_key) DO UPDATE
    SET setting_value = EXCLUDED.setting_value,
        updated_at = now(),
        updated_by = auth.uid();

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_vehicle_catalog() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_save_vehicle_catalog(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_vehicle_catalog() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_save_vehicle_catalog(jsonb) TO authenticated;
