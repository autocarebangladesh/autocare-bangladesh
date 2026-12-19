-- Expose seller fulfilment progress in guest order tracking and give Super Admin
-- a guarded, seller-aware order-item detail RPC. No order or product rows are changed.

create or replace function public.acb_guest_track_order(p_order_id uuid, p_phone text)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_order jsonb;
begin
  select jsonb_build_object(
    'order_id', o.id,
    'total_amount', o.total_amount,
    'delivery_area', o.delivery_area,
    'delivery_fee', o.delivery_fee,
    'order_status', o.status,
    'created_at', o.created_at,
    'payment_status', pay.status,
    'delivery_status', del.status,
    'carrier_name', del.carrier_name,
    'tracking_number', del.tracking_number,
    'shipped_at', del.shipped_at,
    'estimated_delivery_date', del.estimated_delivery_date,
    'delivered_at', del.delivered_at,
    'tracking_note', del.tracking_note,
    'items', coalesce(items.rows, '[]'::jsonb)
  )
  into v_order
  from public.acb_orders o
  left join lateral (
    select p.status
    from public.acb_payments p
    where p.order_id = o.id and p.archived_at is null
    order by p.created_at desc limit 1
  ) pay on true
  left join lateral (
    select d.status, d.carrier_name, d.tracking_number, d.shipped_at,
           d.estimated_delivery_date, d.delivered_at, d.tracking_note
    from public.acb_delivery_jobs d
    where d.order_id = o.id and d.archived_at is null
    order by d.created_at desc limit 1
  ) del on true
  left join lateral (
    select jsonb_agg(
      jsonb_build_object(
        'product_name', i.product_name,
        'quantity', i.quantity,
        'line_total', i.line_total,
        'seller_status', coalesce(i.seller_status, 'pending'),
        'seller_note', i.seller_note,
        'seller_updated_at', i.seller_updated_at
      ) order by i.created_at
    ) as rows
    from public.acb_order_items i
    where i.order_id = o.id
  ) items on true
  where o.id = p_order_id
    and regexp_replace(o.customer_phone, '[^0-9]', '', 'g') =
        regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')
    and o.archived_at is null;

  if v_order is null then
    raise exception 'Order not found. Check Order ID and mobile number.';
  end if;
  return v_order;
end;
$function$;

create or replace function public.admin_list_order_items_with_seller(p_order_id uuid)
returns table(
  product_name text,
  unit_price numeric,
  quantity integer,
  line_total numeric,
  seller_shop_name text,
  seller_status text,
  seller_note text
)
language plpgsql
security definer
set search_path to ''
as $function$
begin
  perform public.acb_require_super_admin();

  if not exists (
    select 1 from public.acb_orders o
    where o.id = p_order_id and o.archived_at is null
  ) then
    raise exception 'Active order not found';
  end if;

  return query
    select
      i.product_name,
      i.unit_price,
      i.quantity,
      i.line_total,
      coalesce(s.shop_name, 'বিক্রেতার তথ্য নেই'),
      coalesce(i.seller_status, 'pending'),
      coalesce(i.seller_note, '')
    from public.acb_order_items i
    left join public.acb_products p on p.id = i.product_id
    left join public.sellers s on s.user_id = p.seller_user_id
    where i.order_id = p_order_id
    order by i.created_at;
end;
$function$;

revoke all on function public.admin_list_order_items_with_seller(uuid) from public, anon;
grant execute on function public.admin_list_order_items_with_seller(uuid) to authenticated;
