-- AutoCare Bangladesh: Customer self-service profile setup
-- Safe additive migration; existing customer records are preserved.

create or replace function public.acb_update_my_customer_profile(
  p_full_name text,
  p_phone text,
  p_district text default '',
  p_address text default ''
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Login required';
  end if;

  if not exists (
    select 1 from public.profiles
    where id = v_user_id
      and role = 'customer'
      and archived_at is null
  ) then
    raise exception 'Active customer account required';
  end if;

  if nullif(trim(coalesce(p_full_name, '')), '') is null
     or nullif(trim(coalesce(p_phone, '')), '') is null then
    raise exception 'Name and mobile number are required';
  end if;

  update public.profiles
  set full_name = trim(p_full_name),
      phone = trim(p_phone),
      district = coalesce(trim(p_district), ''),
      address = coalesce(trim(p_address), '')
  where id = v_user_id;
end;
$$;

revoke all on function public.acb_update_my_customer_profile(text,text,text,text) from public, anon;
grant execute on function public.acb_update_my_customer_profile(text,text,text,text) to authenticated;
