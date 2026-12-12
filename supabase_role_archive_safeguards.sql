-- AutoCare Bangladesh: role lifecycle and archive access safeguards
-- Additive security update. No tables or user records are deleted.

CREATE OR REPLACE FUNCTION public.admin_update_seller_status(p_seller_id uuid,p_status text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_user_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_status NOT IN ('approved','rejected') THEN RAISE EXCEPTION 'Invalid seller status'; END IF;
  UPDATE public.sellers SET status=p_status
  WHERE id=p_seller_id AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Seller not found or archived'; END IF;
  UPDATE public.profiles SET role=CASE WHEN p_status='approved' THEN 'seller' ELSE 'customer' END
  WHERE id=v_user_id AND role IN ('customer','seller');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_garage_status(p_id uuid,p_status text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_user_id uuid;
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_status NOT IN ('approved','rejected') THEN RAISE EXCEPTION 'Invalid status'; END IF;
  UPDATE public.acb_garage_applications SET status=p_status
  WHERE id=p_id AND archived_at IS NULL
  RETURNING user_id INTO v_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Garage application not found or archived'; END IF;
  UPDATE public.profiles SET role=CASE WHEN p_status='approved' THEN 'garage' ELSE 'customer' END
  WHERE id=v_user_id AND role IN ('customer','garage');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_archive(p_entity text,p_id uuid,p_archive boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_count integer; v_user_id uuid; v_status text;
BEGIN
  PERFORM public.acb_require_super_admin();
  IF p_entity='customers' THEN
    IF EXISTS(SELECT 1 FROM public.profiles WHERE id=p_id AND role='super_admin') THEN
      RAISE EXCEPTION 'Super Admin account cannot be archived';
    END IF;
    UPDATE public.profiles SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id AND role='customer';
  ELSIF p_entity='sellers' THEN
    UPDATE public.sellers SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id RETURNING user_id,status INTO v_user_id,v_status;
    IF FOUND THEN
      IF p_archive THEN
        UPDATE public.profiles SET role='customer' WHERE id=v_user_id AND role='seller';
      ELSIF v_status='approved' THEN
        UPDATE public.profiles SET role='seller' WHERE id=v_user_id AND role='customer' AND archived_at IS NULL;
      END IF;
    END IF;
  ELSIF p_entity='garages' THEN
    UPDATE public.acb_garage_applications SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END
    WHERE id=p_id RETURNING user_id,status INTO v_user_id,v_status;
    IF FOUND THEN
      IF p_archive THEN
        UPDATE public.profiles SET role='customer' WHERE id=v_user_id AND role='garage';
      ELSIF v_status='approved' THEN
        UPDATE public.profiles SET role='garage' WHERE id=v_user_id AND role='customer' AND archived_at IS NULL;
      END IF;
    END IF;
  ELSIF p_entity='products' THEN
    UPDATE public.acb_products SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='orders' THEN
    UPDATE public.acb_orders SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='payments' THEN
    UPDATE public.acb_payments SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='delivery' THEN
    UPDATE public.acb_delivery_jobs SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='commission' THEN
    UPDATE public.acb_commission_rules SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE id=p_id;
  ELSIF p_entity='staff' THEN
    UPDATE public.acb_staff_permissions SET archived_at=CASE WHEN p_archive THEN now() ELSE NULL END WHERE user_id=p_id;
  ELSE
    RAISE EXCEPTION 'Unsupported archive category';
  END IF;
  GET DIAGNOSTICS v_count=ROW_COUNT;
  IF v_count=0 THEN RAISE EXCEPTION 'Record not found or not permitted'; END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_seller_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_garage_status(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_set_archive(text,uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_update_seller_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_garage_status(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_archive(text,uuid,boolean) TO authenticated;
