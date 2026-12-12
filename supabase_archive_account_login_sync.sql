-- AutoCare Bangladesh: keep Seller/Garage login in sync with archive state.
-- Existing business records are preserved; this only updates archive timestamps.

CREATE OR REPLACE FUNCTION public.admin_set_archive(
  p_entity text,
  p_id uuid,
  p_archive boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count integer;
  v_user_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();

  IF p_entity = 'customers' THEN
    IF EXISTS (SELECT 1 FROM public.profiles WHERE id=p_id AND role='super_admin') THEN
      RAISE EXCEPTION 'Super Admin account cannot be archived';
    END IF;
    UPDATE public.profiles
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id AND role='customer';
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'sellers' THEN
    UPDATE public.sellers
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id
    RETURNING user_id INTO v_user_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    IF v_count > 0 THEN
      UPDATE public.profiles
      SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
      WHERE id=v_user_id AND role='seller';
    END IF;

  ELSIF p_entity = 'garages' THEN
    UPDATE public.acb_garage_applications
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id
    RETURNING user_id INTO v_user_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    IF v_count > 0 THEN
      UPDATE public.profiles
      SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
      WHERE id=v_user_id AND role='garage';
    END IF;

  ELSIF p_entity = 'products' THEN
    UPDATE public.acb_products
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'orders' THEN
    UPDATE public.acb_orders
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'payments' THEN
    UPDATE public.acb_payments
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'delivery' THEN
    UPDATE public.acb_delivery_jobs
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'commission' THEN
    UPDATE public.acb_commission_rules
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSIF p_entity = 'staff' THEN
    UPDATE public.acb_staff_permissions
    SET archived_at = CASE WHEN p_archive THEN now() ELSE NULL END,
        active = CASE WHEN p_archive THEN false ELSE active END
    WHERE user_id=p_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;

  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;

  IF v_count = 0 THEN
    RAISE EXCEPTION 'Record not found or not permitted';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_archive(text,uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_archive(text,uuid,boolean) TO authenticated;
