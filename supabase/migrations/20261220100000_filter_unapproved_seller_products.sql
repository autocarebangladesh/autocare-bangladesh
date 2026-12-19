-- Hide marketplace products owned by sellers whose shop or account is not approved/active.
-- Admin-managed catalog rows without seller_user_id remain publicly visible.
CREATE OR REPLACE FUNCTION public.public_list_marketplace_products_v3()
RETURNS TABLE(
  id uuid, name text, category text, price numeric, stock integer,
  image_url text, description text, condition_label text, district text,
  brand text, subcategory text, vehicle_brand text, vehicle_model text,
  oil_grade text, pack_size text
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT p.id,p.name,p.category,p.price,p.stock,p.image_url,p.description,
         p.condition_label,p.district,p.brand,p.subcategory,p.vehicle_brand,
         p.vehicle_model,p.oil_grade,p.pack_size
  FROM public.acb_products p
  WHERE p.active=true AND p.archived_at IS NULL
    AND (
      p.seller_user_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.sellers s
        JOIN public.profiles pr ON pr.id=s.user_id
        WHERE s.user_id=p.seller_user_id
          AND s.status='approved'
          AND s.archived_at IS NULL
          AND pr.role='seller'
          AND pr.archived_at IS NULL
      )
    )
  ORDER BY p.created_at DESC;
$function$;

CREATE OR REPLACE FUNCTION public.public_list_marketplace_products_v2()
RETURNS TABLE(
  id uuid, name text, category text, price numeric, stock integer,
  image_url text, description text, condition_label text, district text
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT p.id,p.name,p.category,p.price,p.stock,p.image_url,
         p.description,p.condition_label,p.district
  FROM public.acb_products p
  WHERE p.active=true AND p.archived_at IS NULL
    AND (
      p.seller_user_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.sellers s
        JOIN public.profiles pr ON pr.id=s.user_id
        WHERE s.user_id=p.seller_user_id
          AND s.status='approved'
          AND s.archived_at IS NULL
          AND pr.role='seller'
          AND pr.archived_at IS NULL
      )
    )
  ORDER BY p.created_at DESC;
$function$;
