-- Secure Admin-managed bKash/Nagad commission receiving numbers.
create or replace function public.admin_get_commission_payment_numbers()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v jsonb;
begin
 perform public.acb_require_super_admin();
 select setting_value into v from public.acb_app_settings where setting_key='commission_payment_numbers';
 return coalesce(v,jsonb_build_object('bKash','01856548612','Nagad','01856548612'));
end;
$$;

create or replace function public.admin_save_commission_payment_numbers(p_bkash text,p_nagad text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
 perform public.acb_require_super_admin();
 if coalesce(p_bkash,'') !~ '^01[3-9][0-9]{8}$' or coalesce(p_nagad,'') !~ '^01[3-9][0-9]{8}$' then
  raise exception 'সঠিক ১১ সংখ্যার বাংলাদেশি মোবাইল নম্বর দিন';
 end if;
 insert into public.acb_app_settings(setting_key,setting_value,updated_at,updated_by)
 values('commission_payment_numbers',jsonb_build_object('bKash',p_bkash,'Nagad',p_nagad),now(),auth.uid())
 on conflict(setting_key) do update set setting_value=excluded.setting_value,updated_at=now(),updated_by=auth.uid();
end;
$$;

create or replace function public.seller_get_commission_payment_numbers()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v jsonb;
begin
 if not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role::text='seller') then
  raise exception 'শুধু লগইন করা Seller এই নম্বর দেখতে পারবেন';
 end if;
 select setting_value into v from public.acb_app_settings where setting_key='commission_payment_numbers';
 return coalesce(v,jsonb_build_object('bKash','01856548612','Nagad','01856548612'));
end;
$$;

revoke all on function public.admin_get_commission_payment_numbers() from public,anon;
revoke all on function public.admin_save_commission_payment_numbers(text,text) from public,anon;
revoke all on function public.seller_get_commission_payment_numbers() from public,anon;
grant execute on function public.admin_get_commission_payment_numbers() to authenticated;
grant execute on function public.admin_save_commission_payment_numbers(text,text) to authenticated;
grant execute on function public.seller_get_commission_payment_numbers() to authenticated;
