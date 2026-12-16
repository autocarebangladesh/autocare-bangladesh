-- AutoCare Bangladesh: public product details RPC (additive, non-destructive)
CREATE OR REPLACE FUNCTION public.public_list_marketplace_products_v2()
RETURNS TABLE (
  id uuid,
  name text,
  category text,
  price numeric,
  stock integer,
  image_url text,
  description text,
  condition_label text,
  district text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.id, p.name, p.category, p.price, p.stock, p.image_url,
         p.description, p.condition_label, p.district
  FROM public.acb_products p
  WHERE p.active = true AND p.archived_at IS NULL
  ORDER BY p.created_at DESC;
$$;
REVOKE ALL ON FUNCTION public.public_list_marketplace_products_v2() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_marketplace_products_v2() TO anon, authenticated;
