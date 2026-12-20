-- Restrict seller commission payment requests to bKash and Nagad.
-- Prevent the same pending commission from being submitted more than once.
CREATE OR REPLACE FUNCTION public.seller_request_commission_payment(
  p_commission_ids uuid[],
  p_method text,
  p_reference text DEFAULT ''::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_total numeric(12,2);
  v_id uuid;
  v_count integer;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='seller' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  IF coalesce(array_length(p_commission_ids,1),0)<1
     OR array_length(p_commission_ids,1)>100 THEN
    RAISE EXCEPTION 'কমিশনের বকেয়া নির্বাচন করুন';
  END IF;

  IF p_method NOT IN ('bKash','Nagad') THEN
    RAISE EXCEPTION 'শুধু বিকাশ অথবা নগদ পেমেন্ট গ্রহণ করা হয়';
  END IF;

  IF coalesce(length(trim(p_reference)),0)<10 OR length(p_reference)>200 THEN
    RAISE EXCEPTION 'পেমেন্ট নম্বর ও Transaction ID দিন';
  END IF;

  IF EXISTS (
    SELECT 1 FROM unnest(p_commission_ids) x
    GROUP BY x HAVING count(*)>1
  ) THEN
    RAISE EXCEPTION 'Duplicate commission selected';
  END IF;

  SELECT sum(c.commission_amount),count(*)
    INTO v_total,v_count
  FROM public.acb_order_commissions c
  WHERE c.id=ANY(p_commission_ids)
    AND c.seller_user_id=v_uid
    AND c.status='pending';

  IF v_total IS NULL OR v_count<>array_length(p_commission_ids,1) THEN
    RAISE EXCEPTION 'নির্বাচিত কমিশন পাওয়া যায়নি অথবা আগেই পরিশোধিত';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.acb_commission_payment_requests r
    WHERE r.seller_user_id=v_uid
      AND r.status='pending'
      AND r.commission_ids && p_commission_ids
  ) THEN
    RAISE EXCEPTION 'এই কমিশনের জন্য একটি পেমেন্ট অনুরোধ ইতিমধ্যে অপেক্ষমাণ আছে';
  END IF;

  INSERT INTO public.acb_commission_payment_requests
    (seller_user_id,commission_ids,amount,method,reference)
  VALUES
    (v_uid,p_commission_ids,v_total,p_method,left(trim(p_reference),200))
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$function$;
