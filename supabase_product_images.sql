-- AutoCare Bangladesh product image upload setup
-- Run once in Supabase SQL Editor.
alter table public.acb_products add column if not exists image_url text not null default '';
insert into storage.buckets (id, name, public) values ('product-images','product-images',true)
on conflict (id) do update set public=true;
drop policy if exists "Super admins upload product images" on storage.objects;
create policy "Super admins upload product images" on storage.objects for insert to authenticated
with check (bucket_id='product-images' and exists (
 select 1 from public.profiles p where p.id=auth.uid() and p.role='super_admin'
));
create or replace function public.admin_add_product(p_name text,p_category text,p_price numeric,p_stock integer,p_image_url text default '')
returns uuid language plpgsql security definer set search_path=''
as $$
declare new_id uuid;
begin
 perform public.acb_require_super_admin();
 insert into public.acb_products(name,category,price,stock,active,image_url)
 values(p_name,coalesce(p_category,''),p_price,p_stock,true,coalesce(p_image_url,''))
 returning id into new_id;
 return new_id;
end;
$$;
revoke all on function public.admin_add_product(text,text,numeric,integer,text) from public,anon;
grant execute on function public.admin_add_product(text,text,numeric,integer,text) to authenticated;
