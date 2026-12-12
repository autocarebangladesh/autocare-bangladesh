-- AutoCare Bangladesh: Super Admin approval for seller-submitted products
-- Additive and data-preserving migration.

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
    AND seller_user_id IS NOT NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Seller-submitted product not found';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_marketplace_product_status(uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_marketplace_product_status(uuid, boolean) TO authenticated;
