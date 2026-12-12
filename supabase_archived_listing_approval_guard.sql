-- AutoCare Bangladesh: block approval changes on archived ads and seller products.
-- Archived listings remain stored and must be restored before status changes.

CREATE OR REPLACE FUNCTION public.admin_set_classified_status(
  p_id uuid,
  p_active boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_id
    AND contact_phone <> ''
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active advertisement not found; restore archived record first';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_marketplace_product_status(
  p_product_id uuid,
  p_active boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.acb_require_super_admin();

  UPDATE public.acb_products
  SET active = p_active
  WHERE id = p_product_id
    AND seller_user_id IS NOT NULL
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active seller product not found; restore archived record first';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_classified_status(uuid,boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_marketplace_product_status(uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_classified_status(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_marketplace_product_status(uuid,boolean) TO authenticated;
