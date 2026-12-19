-- Keep the public sponsored-ad view subject to the underlying table's RLS.
-- Only active, approved, unexpired ads are visible; payment/admin fields remain private.

DROP POLICY IF EXISTS acb_paid_ads_public_live_read ON public.acb_paid_ad_requests;
CREATE POLICY acb_paid_ads_public_live_read
ON public.acb_paid_ad_requests
FOR SELECT
TO anon, authenticated
USING (
  status = 'approved'
  AND starts_at <= now()
  AND expires_at > now()
);

-- Grant anon only the columns required by the public view and its predicate.
GRANT SELECT (
  id, ad_type, title, description, image_url, target_url,
  business_name, starts_at, expires_at, status
) ON public.acb_paid_ad_requests TO anon;

ALTER VIEW public.acb_public_sponsored_ads
SET (security_invoker = true);
