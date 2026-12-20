-- Seller-owned product editing: expose only the current seller's own products.
CREATE OR REPLACE FUNCTION public.seller_list_my_products_v2()
RETURNS TABLE(
  product_id uuid,
  product_name text,
  category text,
  price numeric,
  stock integer,
  is_active boolean,
  listing_type text,
  district text,
  created_at timestamptz,
  description text,
  image_url text,
  brand text,
  subcategory text,
  vehicle_brand text,
  vehicle_model text,
  oil_grade text,
  pack_size text,
  contact_phone text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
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
         p.listing_type, p.district, p.created_at, p.description,
         p.image_url, p.brand, p.subcategory, p.vehicle_brand,
         p.vehicle_model, p.oil_grade, p.pack_size, p.contact_phone
  FROM public.acb_products p
  WHERE p.seller_user_id = auth.uid()
    AND p.archived_at IS NULL
  ORDER BY p.created_at DESC;
END;
$function$;

CREATE OR REPLACE FUNCTION public.seller_update_my_product_details(
  p_product_id uuid,
  p_name text,
  p_category text,
  p_price numeric,
  p_stock integer,
  p_description text,
  p_district text,
  p_phone text,
  p_image_url text,
  p_brand text,
  p_subcategory text,
  p_vehicle_brand text,
  p_vehicle_model text,
  p_oil_grade text,
  p_pack_size text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND role = 'seller'
      AND archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF p_product_id IS NULL
     OR coalesce(trim(p_name), '') = ''
     OR coalesce(trim(p_category), '') = ''
     OR p_price IS NULL OR p_price <= 0
     OR p_stock IS NULL OR p_stock < 0
     OR coalesce(trim(p_description), '') = ''
     OR coalesce(trim(p_district), '') = ''
     OR coalesce(trim(p_phone), '') = ''
     OR coalesce(trim(p_image_url), '') = '' THEN
    RAISE EXCEPTION 'সব তথ্য সঠিকভাবে পূরণ করুন';
  END IF;

  UPDATE public.acb_products
  SET name = trim(p_name),
      category = trim(p_category),
      price = p_price,
      stock = p_stock,
      description = trim(p_description),
      district = trim(p_district),
      contact_phone = trim(p_phone),
      image_url = trim(p_image_url),
      brand = coalesce(trim(p_brand), ''),
      subcategory = coalesce(trim(p_subcategory), ''),
      vehicle_brand = coalesce(trim(p_vehicle_brand), ''),
      vehicle_model = coalesce(trim(p_vehicle_model), ''),
      oil_grade = coalesce(trim(p_oil_grade), ''),
      pack_size = coalesce(trim(p_pack_size), '')
  WHERE id = p_product_id
    AND seller_user_id = auth.uid()
    AND archived_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Product not found or not owned by this seller';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.seller_list_my_products_v2() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_list_my_products_v2() TO authenticated;
REVOKE ALL ON FUNCTION public.seller_update_my_product_details(uuid,text,text,numeric,integer,text,text,text,text,text,text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.seller_update_my_product_details(uuid,text,text,numeric,integer,text,text,text,text,text,text,text,text,text,text) TO authenticated;
