-- AutoCare Bangladesh: secure admin modules
-- Run this entire file once in Supabase SQL Editor as project owner.
create table if not exists public.acb_garage_applications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 garage_name text not null, owner_name text not null default '', phone text not null default '',
 district text not null default '', address text not null default '', status text not null default 'pending'
 check(status in ('pending','approved','rejected')), created_at timestamptz not null default now()
);
create table if not exists public.acb_products (
 id uuid primary key default gen_random_uuid(), seller_user_id uuid references auth.users(id),
 name text not null, category text not null default '', price numeric(12,2) not null default 0 check(price>=0),
 stock integer not null default 0 check(stock>=0), active boolean not null default false,
 created_at timestamptz not null default now()
);
create table if not exists public.acb_orders (
 id uuid primary key default gen_random_uuid(), customer_id uuid references auth.users(id),
 total_amount numeric(12,2) not null default 0 check(total_amount>=0),
 status text not null default 'pending' check(status in ('pending','confirmed','processing','shipped','delivered','cancelled')),
 created_at timestamptz not null default now()
);
create table if not exists public.acb_payments (
 id uuid primary key default gen_random_uuid(), order_id uuid references public.acb_orders(id) on delete set null,
 amount numeric(12,2) not null default 0 check(amount>=0), method text not null default '',
 reference text not null default '', status text not null default 'pending'
 check(status in ('pending','verified','rejected')), created_at timestamptz not null default now()
);
create table if not exists public.acb_delivery_jobs (
 id uuid primary key default gen_random_uuid(), order_id uuid references public.acb_orders(id) on delete cascade,
 delivery_method text not null default 'seller', status text not null default 'pending'
 check(status in ('pending','assigned','picked_up','in_transit','delivered','failed')),
 tracking_note text not null default '', created_at timestamptz not null default now()
);
create table if not exists public.acb_commission_rules (
 id uuid primary key default gen_random_uuid(), role text not null unique,
 rate_percent numeric(5,2) not null default 0 check(rate_percent between 0 and 100),
 active boolean not null default true, updated_at timestamptz not null default now()
);
create table if not exists public.acb_staff_permissions (
 user_id uuid primary key references auth.users(id) on delete cascade,
 can_manage_products boolean not null default false, can_manage_orders boolean not null default false,
 can_manage_delivery boolean not null default false, active boolean not null default true,
 created_at timestamptz not null default now()
);
alter table public.acb_garage_applications enable row level security;
alter table public.acb_products enable row level security;
alter table public.acb_orders enable row level security;
alter table public.acb_payments enable row level security;
alter table public.acb_delivery_jobs enable row level security;
alter table public.acb_commission_rules enable row level security;
alter table public.acb_staff_permissions enable row level security;

create or replace function public.acb_require_super_admin()
returns void language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or not exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='super_admin') then
  raise exception 'Super Admin access required';
 end if;
end; $$;
revoke all on function public.acb_require_super_admin() from public, anon, authenticated;

create or replace function public.admin_list_garage_applications()
returns setof public.acb_garage_applications language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_garage_applications order by created_at desc; end; $$;
create or replace function public.admin_list_marketplace_products()
returns setof public.acb_products language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_products order by created_at desc; end; $$;
create or replace function public.admin_list_marketplace_orders()
returns setof public.acb_orders language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_orders order by created_at desc; end; $$;
create or replace function public.admin_list_payment_records()
returns setof public.acb_payments language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_payments order by created_at desc; end; $$;
create or replace function public.admin_list_delivery_jobs()
returns setof public.acb_delivery_jobs language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_delivery_jobs order by created_at desc; end; $$;
create or replace function public.admin_list_commission_rules()
returns setof public.acb_commission_rules language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_commission_rules order by role; end; $$;
create or replace function public.admin_list_staff_permissions()
returns setof public.acb_staff_permissions language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); return query select * from public.acb_staff_permissions order by created_at desc; end; $$;

create or replace function public.admin_set_garage_status(p_id uuid,p_status text)
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if p_status not in ('approved','rejected') then raise exception 'Invalid status'; end if; update public.acb_garage_applications set status=p_status where id=p_id; if not found then raise exception 'Garage not found'; end if; end; $$;
create or replace function public.admin_add_product(p_name text,p_category text,p_price numeric,p_stock integer)
returns uuid language plpgsql security definer set search_path=''
as $$ declare new_id uuid; begin perform public.acb_require_super_admin(); insert into public.acb_products(name,category,price,stock,active) values(p_name,p_category,p_price,p_stock,true) returning id into new_id; return new_id; end; $$;
create or replace function public.admin_set_order_status(p_id uuid,p_status text)
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if p_status not in ('pending','confirmed','processing','shipped','delivered','cancelled') then raise exception 'Invalid status'; end if; update public.acb_orders set status=p_status where id=p_id; if not found then raise exception 'Order not found'; end if; end; $$;
create or replace function public.admin_set_payment_status(p_id uuid,p_status text)
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if p_status not in ('pending','verified','rejected') then raise exception 'Invalid status'; end if; update public.acb_payments set status=p_status where id=p_id; if not found then raise exception 'Payment not found'; end if; end; $$;
create or replace function public.admin_set_delivery_status(p_id uuid,p_status text,p_note text default '')
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if p_status not in ('pending','assigned','picked_up','in_transit','delivered','failed') then raise exception 'Invalid status'; end if; update public.acb_delivery_jobs set status=p_status,tracking_note=coalesce(p_note,'') where id=p_id; if not found then raise exception 'Delivery job not found'; end if; end; $$;
create or replace function public.admin_set_commission(p_role text,p_rate numeric,p_active boolean default true)
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if p_rate<0 or p_rate>100 then raise exception 'Rate must be 0-100'; end if; insert into public.acb_commission_rules(role,rate_percent,active) values(p_role,p_rate,p_active) on conflict(role) do update set rate_percent=excluded.rate_percent,active=excluded.active,updated_at=now(); end; $$;
create or replace function public.admin_set_staff_permissions(p_user_id uuid,p_products boolean,p_orders boolean,p_delivery boolean,p_active boolean)
returns void language plpgsql security definer set search_path=''
as $$ begin perform public.acb_require_super_admin(); if exists(select 1 from public.profiles where id=p_user_id and role='super_admin') then raise exception 'Super Admin cannot be changed'; end if; if not exists(select 1 from public.profiles where id=p_user_id and role='staff_admin') then raise exception 'User must already have staff_admin role'; end if; insert into public.acb_staff_permissions(user_id,can_manage_products,can_manage_orders,can_manage_delivery,active) values(p_user_id,p_products,p_orders,p_delivery,p_active) on conflict(user_id) do update set can_manage_products=excluded.can_manage_products,can_manage_orders=excluded.can_manage_orders,can_manage_delivery=excluded.can_manage_delivery,active=excluded.active; end; $$;

create or replace function public.submit_garage_application(p_garage_name text,p_owner_name text,p_phone text,p_district text,p_address text)
returns uuid language plpgsql security definer set search_path=''
as $$ declare new_id uuid; begin if auth.uid() is null then raise exception 'Login required'; end if; if exists(select 1 from public.acb_garage_applications where user_id=auth.uid()) then raise exception 'Garage application already exists'; end if; insert into public.acb_garage_applications(user_id,garage_name,owner_name,phone,district,address) values(auth.uid(),p_garage_name,p_owner_name,p_phone,p_district,p_address) returning id into new_id; return new_id; end; $$;

revoke all on function public.admin_list_garage_applications() from public,anon;
revoke all on function public.admin_list_marketplace_products() from public,anon;
revoke all on function public.admin_list_marketplace_orders() from public,anon;
revoke all on function public.admin_list_payment_records() from public,anon;
revoke all on function public.admin_list_delivery_jobs() from public,anon;
revoke all on function public.admin_list_commission_rules() from public,anon;
revoke all on function public.admin_list_staff_permissions() from public,anon;
revoke all on function public.admin_set_garage_status(uuid,text) from public,anon;
revoke all on function public.admin_add_product(text,text,numeric,integer) from public,anon;
revoke all on function public.admin_set_order_status(uuid,text) from public,anon;
revoke all on function public.admin_set_payment_status(uuid,text) from public,anon;
revoke all on function public.admin_set_delivery_status(uuid,text,text) from public,anon;
revoke all on function public.admin_set_commission(text,numeric,boolean) from public,anon;
revoke all on function public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean) from public,anon;
revoke all on function public.submit_garage_application(text,text,text,text,text) from public,anon;
grant execute on function public.admin_list_garage_applications() to authenticated;
grant execute on function public.admin_list_marketplace_products() to authenticated;
grant execute on function public.admin_list_marketplace_orders() to authenticated;
grant execute on function public.admin_list_payment_records() to authenticated;
grant execute on function public.admin_list_delivery_jobs() to authenticated;
grant execute on function public.admin_list_commission_rules() to authenticated;
grant execute on function public.admin_list_staff_permissions() to authenticated;
grant execute on function public.admin_set_garage_status(uuid,text) to authenticated;
grant execute on function public.admin_add_product(text,text,numeric,integer) to authenticated;
grant execute on function public.admin_set_order_status(uuid,text) to authenticated;
grant execute on function public.admin_set_payment_status(uuid,text) to authenticated;
grant execute on function public.admin_set_delivery_status(uuid,text,text) to authenticated;
grant execute on function public.admin_set_commission(text,numeric,boolean) to authenticated;
grant execute on function public.admin_set_staff_permissions(uuid,boolean,boolean,boolean,boolean) to authenticated;
grant execute on function public.submit_garage_application(text,text,text,text,text) to authenticated;
