-- AutoCare Bangladesh: active-customer checkout and payment guards
-- Additive safety migration. Does not delete or rewrite existing records.
-- Run this whole file in Supabase SQL Editor.

CREATE OR REPLACE FUNCTION public.acb_guard_customer_order_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NEW.customer_id IS DISTINCT FROM auth.uid()
     OR NOT EXISTS (
       SELECT 1 FROM public.profiles p
       WHERE p.id = auth.uid()
         AND p.role = 'customer'
         AND p.archived_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Active Customer account required to place an order';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.acb_guard_customer_order_item_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.acb_orders o
    JOIN public.profiles p ON p.id = o.customer_id
    WHERE o.id = NEW.order_id
      AND o.customer_id = auth.uid()
      AND o.archived_at IS NULL
      AND p.role = 'customer'
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Active customer order required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.acb_products p
    WHERE p.id = NEW.product_id
      AND p.active = true
      AND p.archived_at IS NULL
  ) THEN
    RAISE EXCEPTION 'Product is not available for ordering';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.acb_guard_customer_payment_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT EXISTS (
       SELECT 1
       FROM public.acb_orders o
       JOIN public.profiles p ON p.id = o.customer_id
       WHERE o.id = NEW.order_id
         AND o.customer_id = auth.uid()
         AND o.archived_at IS NULL
         AND o.status <> 'cancelled'
         AND p.role = 'customer'
         AND p.archived_at IS NULL
     ) THEN
    RAISE EXCEPTION 'Active customer and non-archived order required for payment';
  END IF;
  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_order_guard'
      AND tgrelid = 'public.acb_orders'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_order_guard
    BEFORE INSERT ON public.acb_orders
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_order_insert();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_order_item_guard'
      AND tgrelid = 'public.acb_order_items'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_order_item_guard
    BEFORE INSERT ON public.acb_order_items
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_order_item_insert();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'acb_active_customer_payment_guard'
      AND tgrelid = 'public.acb_payments'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER acb_active_customer_payment_guard
    BEFORE INSERT ON public.acb_payments
    FOR EACH ROW EXECUTE FUNCTION public.acb_guard_customer_payment_insert();
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.acb_guard_customer_order_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.acb_guard_customer_order_item_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.acb_guard_customer_payment_insert() FROM PUBLIC, anon, authenticated;
