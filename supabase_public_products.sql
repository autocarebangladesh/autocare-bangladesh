-- Public read-only product catalogue for AutoCare Bangladesh
-- Run once in Supabase SQL Editor.
CREATE OR REPLACE FUNCTION public.public_list_marketplace_products()
RETURNS TABLE (
  id uuid,
  name text,
  category text,
  price numeric,
  stock integer,
  image_url text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.id, p.name, p.category, p.price, p.stock, p.image_url
  FROM public.acb_products AS p
  WHERE p.active = true
  ORDER BY p.created_at DESC;
$$;

REVOKE ALL ON FUNCTION public.public_list_marketplace_products() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_marketplace_products() TO anon, authenticated;
