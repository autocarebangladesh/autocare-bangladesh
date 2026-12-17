-- AutoCare Bangladesh customer engagement schema
-- Stage this script for review. Do not run against production without approval.
create table if not exists public.acb_reviews (
  id uuid primary key default gen_random_uuid(),
  reviewer_user_id uuid not null references auth.users(id) on delete cascade,
  target_type text not null check (target_type in ('product','seller','garage')),
  target_id uuid not null,
  rating integer not null check (rating between 1 and 5),
  review_text text not null check (char_length(review_text) between 3 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists acb_reviews_target_idx on public.acb_reviews(target_type,target_id,created_at desc);
alter table public.acb_reviews enable row level security;
drop policy if exists "Public can read reviews" on public.acb_reviews;
create policy "Public can read reviews" on public.acb_reviews for select to anon, authenticated using (true);
drop policy if exists "Customers can review completed purchases" on public.acb_reviews;
create policy "Customers can review completed purchases" on public.acb_reviews for insert to authenticated
with check (
  reviewer_user_id = (select auth.uid())
  and (
    (target_type = 'product' and exists (
      select 1 from public.acb_orders o
      join public.acb_order_items i on i.order_id=o.id
      where o.customer_id=(select auth.uid()) and o.status='delivered'
        and i.product_id=target_id and o.archived_at is null
    ))
    or
    (target_type = 'seller' and exists (
      select 1 from public.acb_orders o
      join public.acb_order_items i on i.order_id=o.id
      join public.acb_products p on p.id=i.product_id
      where o.customer_id=(select auth.uid()) and o.status='delivered'
        and p.seller_user_id=target_id and o.archived_at is null
    ))
    or
    (target_type = 'garage' and exists (
      select 1 from public.acb_garage_bookings b
      where b.customer_id=(select auth.uid()) and b.garage_application_id=target_id
        and b.status='completed' and b.archived_at is null
    ))
  )
);
drop policy if exists "Review owners can remove their reviews" on public.acb_reviews;
create policy "Review owners can remove their reviews" on public.acb_reviews for delete to authenticated
using (reviewer_user_id=(select auth.uid()));

create table if not exists public.acb_support_tickets (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete cascade,
  category text not null default 'general' check (category in ('order','delivery','seller','garage','payment','account','general')),
  subject text not null check (char_length(subject) between 3 and 160),
  message text not null check (char_length(message) between 5 and 4000),
  status text not null default 'open' check (status in ('open','in_progress','resolved','closed')),
  admin_reply text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists acb_support_tickets_customer_idx on public.acb_support_tickets(customer_id,created_at desc);
alter table public.acb_support_tickets enable row level security;
drop policy if exists "Customers can create their own support tickets" on public.acb_support_tickets;
create policy "Customers can create their own support tickets" on public.acb_support_tickets for insert to authenticated
with check (customer_id=(select auth.uid()));
drop policy if exists "Customers can read their own support tickets" on public.acb_support_tickets;
create policy "Customers can read their own support tickets" on public.acb_support_tickets for select to authenticated
using (customer_id=(select auth.uid()));
drop policy if exists "Super admins can manage support tickets" on public.acb_support_tickets;
create policy "Super admins can manage support tickets" on public.acb_support_tickets for all to authenticated
using (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='super_admin' and p.archived_at is null))
with check (exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.role='super_admin' and p.archived_at is null));
grant select on public.acb_reviews to anon, authenticated;
grant insert, delete on public.acb_reviews to authenticated;
grant select, insert on public.acb_support_tickets to authenticated;
grant update, delete on public.acb_support_tickets to authenticated;


-- Add searchable brand and seller shop fields without replacing existing catalogue data.
alter table public.acb_products add column if not exists brand text not null default '';

create or replace function public.public_list_marketplace_products_v3()
returns table(
  id uuid, name text, category text, brand text, price numeric, stock integer,
  image_url text, description text, condition_label text, district text,
  seller_user_id uuid, seller_shop_name text
)
language sql
stable
security definer
set search_path = ''
as $function$
  select p.id, p.name, p.category, p.brand, p.price, p.stock, p.image_url,
         p.description, p.condition_label, p.district,
         p.seller_user_id, coalesce(s.shop_name,'')
  from public.acb_products p
  left join public.sellers s
    on s.user_id=p.seller_user_id and s.archived_at is null
  where p.active=true and p.archived_at is null
  order by p.created_at desc;
$function$;
grant execute on function public.public_list_marketplace_products_v3() to anon, authenticated;
