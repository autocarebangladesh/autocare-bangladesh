-- AutoCare Bangladesh: public marketplace catalogue visibility guard
-- Additive replacement. Keeps existing catalogue fields and preserves all records.
-- Archived products and products owned by archived/non-seller accounts are not public.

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
AS $function$
  SELECT p.id, p.name, p.category, p.price, p.stock, p.image_url
  FROM public.acb_products AS p
  WHERE p.active = true
    AND p.archived_at IS NULL
    AND (
      p.seller_user_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.profiles AS profile
        WHERE profile.id = p.seller_user_id
          AND profile.role = 'seller'
          AND profile.archived_at IS NULL
      )
    )
  ORDER BY p.created_at DESC;
$function$;

REVOKE ALL ON FUNCTION public.public_list_marketplace_products() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_marketplace_products() TO anon, authenticated;
