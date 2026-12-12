-- AutoCare Bangladesh: seller-owned product price and stock management
-- Additive and non-destructive. Sellers can update only their own active listings.

CREATE OR REPLACE FUNCTION public.seller_update_my_product(
  p_product_id uuid,
  p_price numeric,
  p_stock integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'seller'
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF p_product_id IS NULL OR p_price IS NULL OR p_price <= 0
     OR p_stock IS NULL OR p_stock < 0 THEN
    RAISE EXCEPTION 'Enter a valid price and non-negative stock';
  END IF;

  UPDATE public.acb_products
  SET price = p_price,
      stock = p_stock
  WHERE id = p_product_id
    AND seller_user_id = auth.uid()
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found or not owned by this seller';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_update_my_product(uuid,numeric,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_update_my_product(uuid,numeric,integer) TO authenticated;
