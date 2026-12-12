-- AutoCare Bangladesh: hide classified ads owned by archived/inactive accounts.
-- Ensure classified metadata columns exist before creating the public listing function.
-- ADD COLUMN IF NOT EXISTS preserves all existing data.

ALTER TABLE public.acb_products
  ADD COLUMN IF NOT EXISTS description text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS condition_label text NOT NULL DEFAULT 'নতুন',
  ADD COLUMN IF NOT EXISTS district text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS contact_phone text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS listing_type text NOT NULL DEFAULT 'পণ্য';

CREATE OR REPLACE FUNCTION public.public_list_classified_ads()
RETURNS TABLE (
  id uuid, name text, category text, price numeric, image_url text,
  description text, condition_label text, district text,
  contact_phone text, listing_type text, created_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT p.id,p.name,p.category,p.price,p.image_url,p.description,
         p.condition_label,p.district,p.contact_phone,p.listing_type,p.created_at
  FROM public.acb_products AS p
  JOIN public.profiles AS owner_profile
    ON owner_profile.id = p.seller_user_id
  WHERE p.active = true
    AND p.archived_at IS NULL
    AND owner_profile.role IN ('customer','seller','garage')
    AND owner_profile.archived_at IS NULL
  ORDER BY p.created_at DESC
  LIMIT 100;
$function$;

REVOKE ALL ON FUNCTION public.public_list_classified_ads() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_list_classified_ads() TO anon, authenticated;
