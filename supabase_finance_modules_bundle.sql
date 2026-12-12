-- AutoCare Bangladesh: finance modules bundle
-- Run this single file in Supabase SQL Editor to activate the newly added Seller and Garage financial dashboards.
-- Additive only: no existing tables, accounts, orders, or financial records are deleted.

-- AutoCare Bangladesh: seller sales and commission summary
-- Read-only, owner-scoped summary. No existing sales or commission data is changed.

CREATE OR REPLACE FUNCTION public.seller_get_my_sales_summary()
RETURNS TABLE (
  order_count bigint,
  total_sales numeric,
  delivered_sales numeric,
  pending_sales numeric,
  pending_commission numeric,
  paid_commission numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_uid AND p.role='seller' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Seller account required';
  END IF;

  RETURN QUERY
  WITH sales AS (
    SELECT count(DISTINCT o.id)::bigint AS orders,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status <> 'cancelled'),0)::numeric AS total_value,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status = 'delivered'),0)::numeric AS delivered_value,
      coalesce(sum(oi.line_total) FILTER (WHERE o.status NOT IN ('cancelled','delivered')),0)::numeric AS pending_value
    FROM public.acb_order_items oi
    JOIN public.acb_orders o ON o.id=oi.order_id
    JOIN public.acb_products p ON p.id=oi.product_id
    WHERE p.seller_user_id=v_uid AND p.archived_at IS NULL AND o.archived_at IS NULL
  ), commissions AS (
    SELECT
      coalesce(sum(c.commission_amount) FILTER (WHERE c.status='pending'),0)::numeric AS pending_value,
      coalesce(sum(c.commission_amount) FILTER (WHERE c.status='paid'),0)::numeric AS paid_value
    FROM public.acb_order_commissions c
    WHERE c.seller_user_id=v_uid
  )
  SELECT s.orders,s.total_value,s.delivered_value,s.pending_value,
         c.pending_value,c.paid_value
  FROM sales s CROSS JOIN commissions c;
END;
$function$;

REVOKE ALL ON FUNCTION public.seller_get_my_sales_summary() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.seller_get_my_sales_summary() TO authenticated;


-- AutoCare Bangladesh: Garage income and expense ledger
-- Additive, owner-scoped ledger. Existing garage bookings and records are preserved.

CREATE TABLE IF NOT EXISTS public.acb_garage_finance_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  garage_application_id uuid NOT NULL REFERENCES public.acb_garage_applications(id) ON DELETE CASCADE,
  garage_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  entry_type text NOT NULL CHECK (entry_type IN ('income','expense')),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  description text NOT NULL DEFAULT '',
  entry_date date NOT NULL DEFAULT CURRENT_DATE,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS acb_garage_finance_owner_date_idx
  ON public.acb_garage_finance_entries(garage_user_id, entry_date DESC);

ALTER TABLE public.acb_garage_finance_entries ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.garage_add_my_finance_entry(
  p_entry_type text,
  p_amount numeric,
  p_description text DEFAULT '',
  p_entry_date date DEFAULT CURRENT_DATE
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_garage_id uuid;
  v_entry_id uuid;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid AND p.role = 'garage' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Garage login required';
  END IF;

  IF p_entry_type NOT IN ('income','expense')
     OR p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'আয়/ব্যয়ের ধরন ও সঠিক পরিমাণ দিন';
  END IF;

  SELECT g.id INTO v_garage_id
  FROM public.acb_garage_applications g
  WHERE g.user_id = v_uid AND g.status = 'approved' AND g.archived_at IS NULL
  ORDER BY g.created_at DESC
  LIMIT 1;

  IF v_garage_id IS NULL THEN
    RAISE EXCEPTION 'অনুমোদিত Garage account পাওয়া যায়নি';
  END IF;

  INSERT INTO public.acb_garage_finance_entries
    (garage_application_id, garage_user_id, entry_type, amount, description, entry_date)
  VALUES
    (v_garage_id, v_uid, p_entry_type, p_amount, left(coalesce(trim(p_description),''),500), coalesce(p_entry_date,CURRENT_DATE))
  RETURNING id INTO v_entry_id;

  RETURN v_entry_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.garage_list_my_finance_entries()
RETURNS TABLE (
  entry_id uuid,
  entry_type text,
  amount numeric,
  description text,
  entry_date date,
  total_income numeric,
  total_expense numeric,
  net_amount numeric
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid AND p.role = 'garage' AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active Garage login required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.acb_garage_applications g
    WHERE g.user_id = v_uid AND g.status = 'approved' AND g.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Approved Garage account required';
  END IF;

  RETURN QUERY
  WITH totals AS (
    SELECT
      coalesce(sum(e.amount) FILTER (WHERE e.entry_type='income'),0)::numeric AS income,
      coalesce(sum(e.amount) FILTER (WHERE e.entry_type='expense'),0)::numeric AS expense
    FROM public.acb_garage_finance_entries e
    WHERE e.garage_user_id = v_uid
  )
  SELECT e.id,e.entry_type,e.amount,e.description,e.entry_date,
         t.income,t.expense,(t.income-t.expense)
  FROM public.acb_garage_finance_entries e
  CROSS JOIN totals t
  WHERE e.garage_user_id = v_uid
  ORDER BY e.entry_date DESC,e.created_at DESC
  LIMIT 300;
END;
$function$;


CREATE OR REPLACE FUNCTION public.admin_list_garage_finance_summary()
RETURNS TABLE (
  garage_id uuid,
  garage_name text,
  district text,
  total_income numeric,
  total_expense numeric,
  net_amount numeric,
  entry_count bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM public.acb_require_super_admin();
  RETURN QUERY
  SELECT g.id,g.garage_name,g.district,
         coalesce(sum(e.amount) FILTER (WHERE e.entry_type='income'),0)::numeric,
         coalesce(sum(e.amount) FILTER (WHERE e.entry_type='expense'),0)::numeric,
         (coalesce(sum(e.amount) FILTER (WHERE e.entry_type='income'),0)
          - coalesce(sum(e.amount) FILTER (WHERE e.entry_type='expense'),0))::numeric,
         count(e.id)
  FROM public.acb_garage_applications g
  LEFT JOIN public.acb_garage_finance_entries e ON e.garage_application_id=g.id
  WHERE g.status='approved' AND g.archived_at IS NULL
  GROUP BY g.id,g.garage_name,g.district
  ORDER BY g.garage_name
  LIMIT 500;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_garage_finance_summary() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_list_garage_finance_summary() TO authenticated;

REVOKE ALL ON FUNCTION public.garage_add_my_finance_entry(text,numeric,text,date) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.garage_list_my_finance_entries() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.garage_add_my_finance_entry(text,numeric,text,date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.garage_list_my_finance_entries() TO authenticated;
