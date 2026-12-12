-- AutoCare Bangladesh: seller workspace read-only sales and product views
-- Safe additive migration. Does not modify or delete existing records.

CREATE OR REPLACE FUNCTION public.seller_list_my_products()
RETURNS TABLE (
  product_id uuid,
  product_name text,
  category text,
  price numeric,
  stock integer,
  is_active boolean,
  listing_type text,
  district text,
  created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  SELECT p.id, p.name, p.category, p.price, p.stock, p.active,
         p.listing_type, p.district, p.created_at
  FROM public.acb_products p
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
  ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.seller_list_my_order_items()
RETURNS TABLE (
  order_id uuid,
  product_name text,
  quantity integer,
  line_total numeric,
  order_status text,
  customer_name text,
  customer_phone text,
  delivery_address text,
  order_created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role = 'seller'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  SELECT o.id, oi.product_name, oi.quantity, oi.line_total,
         o.status, o.customer_name, o.customer_phone,
         o.delivery_address, o.created_at
  FROM public.acb_order_items oi
  JOIN public.acb_orders o ON o.id = oi.order_id
  JOIN public.acb_products p ON p.id = oi.product_id
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
    AND o.archived_at IS NULL
  ORDER BY o.created_at DESC
  LIMIT 200;
END;
$$;

REVOKE ALL ON FUNCTION public.seller_list_my_products() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.seller_list_my_order_items() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_list_my_products() TO authenticated;
GRANT EXECUTE ON FUNCTION public.seller_list_my_order_items() TO authenticated;
