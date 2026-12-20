-- Admin Activity Log: capture privileged admin/staff changes without exposing the log table.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.acb_admin_activity_log (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid null references auth.users(id) on delete set null,
  actor_name text,
  actor_role text not null,
  action text not null check (action in ('INSERT','UPDATE','DELETE')),
  table_name text not null,
  record_id text,
  changed_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists acb_admin_activity_log_created_at_idx
  on public.acb_admin_activity_log (created_at desc);
create index if not exists acb_admin_activity_log_actor_idx
  on public.acb_admin_activity_log (actor_user_id, created_at desc);

alter table public.acb_admin_activity_log enable row level security;
revoke all on table public.acb_admin_activity_log from public, anon, authenticated;

create or replace function private.capture_admin_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_actor_name text;
  v_actor_role text;
  v_old jsonb := '{}'::jsonb;
  v_new jsonb := '{}'::jsonb;
  v_record_id text;
  v_changes jsonb := '{}'::jsonb;
begin
  if v_actor is null then
    if tg_op = 'DELETE' then return old; else return new; end if;
  end if;

  select p.full_name, p.role
    into v_actor_name, v_actor_role
  from public.profiles p
  where p.id = v_actor
  limit 1;

  -- Only privileged dashboard users are written to this audit trail.
  if coalesce(v_actor_role, '') not in ('super_admin','staff_admin','staff','admin') then
    if tg_op = 'DELETE' then return old; else return new; end if;
  end if;

  if tg_op in ('UPDATE','DELETE') then v_old := to_jsonb(old); end if;
  if tg_op in ('INSERT','UPDATE') then v_new := to_jsonb(new); end if;

  v_record_id := coalesce(
    v_new->>'id', v_old->>'id',
    v_new->>'user_id', v_old->>'user_id',
    v_new->>'asset_key', v_old->>'asset_key',
    v_new->>'order_id', v_old->>'order_id'
  );

  with keys as (
    select jsonb_object_keys(v_old) as k
    union
    select jsonb_object_keys(v_new) as k
  )
  select coalesce(
    jsonb_object_agg(
      k,
      case
        when k ~* '(password|token|secret|email|phone|mobile|address|credential|api_key)'
          then jsonb_build_object('before','[REDACTED]','after','[REDACTED]')
        else jsonb_build_object('before',v_old->k,'after',v_new->k)
      end
    ),
    '{}'::jsonb
  )
  into v_changes
  from keys
  where v_old->k is distinct from v_new->k
    and k not in ('created_at','updated_at','last_seen_at');

  insert into public.acb_admin_activity_log
    (actor_user_id, actor_name, actor_role, action, table_name, record_id, changed_data)
  values
    (v_actor, v_actor_name, v_actor_role, tg_op, tg_table_name, v_record_id, v_changes);

  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$function$;

revoke all on function private.capture_admin_activity() from public, anon, authenticated;

do $migration$
declare
  v_table text;
  v_tables text[] := array[
    'acb_orders','acb_order_items','acb_products','acb_commission_rules',
    'acb_commission_payment_requests','acb_order_commissions','acb_payments',
    'acb_delivery_jobs','acb_support_tickets','acb_reviews','acb_staff_permissions',
    'acb_paid_ad_requests','acb_garage_bookings','acb_garage_applications',
    'acb_app_settings','acb_seller_commission_accounts','acb_product_suggestions',
    'sellers','garages','profiles','site_assets'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass('public.' || v_table) is not null then
      execute format('drop trigger if exists acb_admin_activity_audit on public.%I', v_table);
      execute format(
        'create trigger acb_admin_activity_audit after insert or update or delete on public.%I for each row execute function private.capture_admin_activity()',
        v_table
      );
    end if;
  end loop;
end;
$migration$;

create or replace function public.admin_list_activity_log(
  p_limit integer default 100,
  p_offset integer default 0,
  p_table_name text default null
)
returns table (
  id uuid,
  actor_user_id uuid,
  actor_name text,
  actor_role text,
  action text,
  table_name text,
  record_id text,
  changed_data jsonb,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.acb_require_super_admin();

  return query
  select l.id, l.actor_user_id, l.actor_name, l.actor_role,
         l.action, l.table_name, l.record_id, l.changed_data, l.created_at
  from public.acb_admin_activity_log l
  where p_table_name is null or l.table_name = p_table_name
  order by l.created_at desc
  limit greatest(1, least(coalesce(p_limit,100),250))
  offset greatest(coalesce(p_offset,0),0);
end;
$function$;

revoke all on function public.admin_list_activity_log(integer,integer,text) from public, anon;
grant execute on function public.admin_list_activity_log(integer,integer,text) to authenticated;
