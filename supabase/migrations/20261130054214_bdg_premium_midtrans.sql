create table public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 100),
  months integer not null check (months between 0 and 36),
  regular_price integer not null,
  sale_price integer not null,
  active boolean not null default true,
  description text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((months = 0 and sale_price = 0 and regular_price = 0) or
         (months > 0 and sale_price >= 1000 and regular_price >= sale_price))
);
create unique index subscription_free_plan on public.subscription_plans(months) where months = 0;
insert into public.subscription_plans (name, months, regular_price, sale_price) values
('Gratis',0,0,0), ('Premium Bulanan',1,20000,20000),
('Premium Semester',6,120000,100000), ('Premium Tahunan',12,240000,180000);

create table public.subscription_payments (
  id uuid primary key default gen_random_uuid(),
  order_id text not null unique,
  driver_id uuid references public.drivers on delete set null,
  plan_id uuid not null references public.subscription_plans,
  request_id uuid not null,
  plan_name text not null,
  months integer not null check (months between 1 and 36),
  amount integer not null check (amount >= 1000),
  environment text not null check (environment in ('sandbox','production')),
  status text not null default 'creating' check (status in ('creating','checkout_failed','pending','paid','deny','cancel','expire','refund','partial_refund','challenge','failure')),
  method text,
  midtrans_id text,
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  verified_at timestamptz,
  activated_at timestamptz,
  checkout_url text,
  unique (driver_id, environment, request_id),
  unique (environment, midtrans_id),
  unique (id, plan_id, environment)
);

create table public.driver_subscriptions (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid references public.drivers on delete set null,
  plan_id uuid not null references public.subscription_plans,
  payment_id uuid not null unique,
  environment text not null check (environment in ('sandbox','production')),
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at),
  revoked_at timestamptz,
  foreign key (payment_id, plan_id, environment) references public.subscription_payments(id, plan_id, environment)
);
create index subscription_driver_expiry on public.driver_subscriptions(driver_id, environment, ends_at desc) where revoked_at is null;
create index subscription_payments_plan on public.subscription_payments(plan_id);
create index subscription_payments_report on public.subscription_payments(environment, created_at desc, id);

create table public.subscription_payment_events (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.subscription_payments,
  event_type text not null,
  status text not null,
  received_at timestamptz not null default now(),
  verified boolean not null,
  result text not null
);
create index subscription_events_payment on public.subscription_payment_events(payment_id);

create table bdg_private.subscription_sandbox_testers (
  driver_id uuid primary key references public.drivers on delete cascade
);
alter table bdg_private.subscription_sandbox_testers enable row level security;
revoke all on bdg_private.subscription_sandbox_testers from public, anon, authenticated;

alter table public.subscription_plans enable row level security;
alter table public.subscription_payments enable row level security;
alter table public.driver_subscriptions enable row level security;
alter table public.subscription_payment_events enable row level security;
revoke all on public.subscription_plans, public.subscription_payments, public.driver_subscriptions, public.subscription_payment_events from public, anon, authenticated;
grant select on public.subscription_plans, public.driver_subscriptions, public.subscription_payment_events to authenticated;
grant select (id, order_id, driver_id, plan_id, plan_name, months, amount, environment, status, method, midtrans_id, created_at, paid_at, activated_at)
  on public.subscription_payments to authenticated;
grant insert (name, months, regular_price, sale_price, active, description),
  update (name, months, regular_price, sale_price, active, description)
  on public.subscription_plans to authenticated;
grant all on public.subscription_plans, public.subscription_payments, public.driver_subscriptions, public.subscription_payment_events to service_role;

create policy subscription_plan_read on public.subscription_plans for select to authenticated
using (active or (select public.current_role()) = 'owner');
create policy subscription_plan_insert on public.subscription_plans for insert to authenticated
with check ((select public.current_role()) = 'owner');
create policy subscription_plan_update on public.subscription_plans for update to authenticated
using ((select public.current_role()) = 'owner') with check ((select public.current_role()) = 'owner');
create policy subscription_payment_read on public.subscription_payments for select to authenticated
using ((select public.current_role()) = 'owner' or
  ((select public.current_role()) = 'driver' and exists
    (select 1 from public.drivers d where d.id = driver_id and d.user_id = (select auth.uid()))));
create policy subscription_period_read on public.driver_subscriptions for select to authenticated
using ((select public.current_role()) = 'owner' or
  ((select public.current_role()) = 'driver' and exists
    (select 1 from public.drivers d where d.id = driver_id and d.user_id = (select auth.uid()))));
create policy subscription_event_read on public.subscription_payment_events for select to authenticated
using ((select public.current_role()) = 'owner');

create function bdg_private.audit_subscription_plan() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.updated_at := now();
  insert into public.audit_logs(actor_id, action, target_table, target_id, old_data, new_data)
  values (auth.uid(), 'subscription_plan_' || lower(tg_op), 'subscription_plans', new.id,
    case when tg_op = 'UPDATE' then to_jsonb(old) end, to_jsonb(new));
  return new;
end;
$$;
revoke all on function bdg_private.audit_subscription_plan() from public, anon, authenticated;
create trigger audit_subscription_plan before insert or update on public.subscription_plans
for each row execute function bdg_private.audit_subscription_plan();

create function bdg_private.subscription_access() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select jsonb_build_object(
      'tester', exists(select from bdg_private.subscription_sandbox_testers t where t.driver_id = d.id),
      'production_until', max(s.ends_at) filter (where s.environment = 'production' and s.starts_at <= now()),
      'sandbox_until', case when bool_or(s.environment = 'sandbox' and s.starts_at <= now()) then
        min(s.ends_at) filter (where s.environment = 'sandbox' and not exists
          (select from public.driver_subscriptions next_period
            where next_period.driver_id = d.id and next_period.environment = 'sandbox'
              and next_period.revoked_at is null and next_period.starts_at = s.ends_at))
      end)
    from public.drivers d
    left join public.driver_subscriptions s on s.driver_id = d.id
      and s.revoked_at is null and s.ends_at > now()
    where d.user_id = auth.uid() and d.erased_at is null and public.current_role() = 'driver'
    group by d.id limit 1
  ), '{"tester":false,"production_until":null,"sandbox_until":null}'::jsonb);
$$;
revoke all on function bdg_private.subscription_access() from public, anon;
grant execute on function bdg_private.subscription_access() to authenticated;

create function public.subscription_access() returns jsonb
language sql stable set search_path = '' as $$ select bdg_private.subscription_access(); $$;
revoke all on function public.subscription_access() from public, anon;
grant execute on function public.subscription_access() to authenticated;

create function public.create_subscription_checkout(p_user uuid, p_plan uuid, p_request uuid)
returns public.subscription_payments language plpgsql set search_path = '' as $$
declare
  driver uuid;
  plan public.subscription_plans;
  payment public.subscription_payments;
begin
  select d.id into strict driver from public.drivers d
    join public.profiles u on u.id = d.user_id and u.role = 'driver'
    join bdg_private.subscription_sandbox_testers t on t.driver_id = d.id
    where d.user_id = p_user and d.erased_at is null for update of d;
  select * into payment from public.subscription_payments
    where driver_id = driver and environment = 'sandbox' and request_id = p_request;
  if found then
    if payment.plan_id <> p_plan then raise exception 'Paket transaksi berbeda'; end if;
    return payment;
  end if;
  select * into strict plan from public.subscription_plans where id = p_plan and active and months > 0;
  if (select count(*) from public.subscription_payments where driver_id = driver
      and environment = 'sandbox' and created_at > now() - interval '1 minute') >= 8 then
    raise exception 'Terlalu banyak transaksi';
  end if;
  insert into public.subscription_payments(order_id, driver_id, plan_id, request_id, plan_name, months, amount, environment)
  values ('bdg-s-' || gen_random_uuid(), driver, plan.id, p_request, plan.name, plan.months, plan.sale_price, 'sandbox')
  returning * into payment;
  return payment;
end;
$$;
grant usage on schema bdg_private to service_role;
grant select on bdg_private.subscription_sandbox_testers to service_role;
revoke all on function public.create_subscription_checkout(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.create_subscription_checkout(uuid, uuid, uuid) to service_role;

create function public.apply_subscription_payment(p_order text, p_amount integer, p_status text,
  p_method text, p_midtrans_id text, p_checked timestamptz, p_event text)
returns void language plpgsql set search_path = '' set timezone = 'Asia/Makassar' as $$
declare
  payment public.subscription_payments;
  starts timestamptz;
  activated boolean := false;
begin
  select * into strict payment from public.subscription_payments
    where environment = 'sandbox' and order_id = p_order for update;
  if payment.amount <> p_amount or p_midtrans_id is null or
    (payment.midtrans_id is not null and payment.midtrans_id <> p_midtrans_id) then
    raise exception 'Identitas transaksi berbeda';
  end if;
  if payment.verified_at > p_checked
    or (payment.status = 'refund' and p_status <> 'refund')
    or (payment.status = 'partial_refund' and p_status not in ('partial_refund','refund'))
    or (payment.activated_at is not null and p_status not in ('paid','refund','partial_refund')) then
    insert into public.subscription_payment_events(payment_id,event_type,status,verified,result)
    values (payment.id,p_event,p_status,true,'ignored_stale');
    return;
  end if;
  if payment.driver_id is not null then
    perform 1 from public.drivers where id = payment.driver_id for update;
    if p_status = 'paid' and payment.activated_at is null then
      select greatest(now(), max(ends_at)) into starts from public.driver_subscriptions
        where driver_id = payment.driver_id and environment = 'sandbox' and revoked_at is null;
      insert into public.driver_subscriptions(driver_id, plan_id, payment_id, environment, starts_at, ends_at)
      values (payment.driver_id, payment.plan_id, payment.id, 'sandbox', starts,
        starts + make_interval(months => payment.months));
      activated := true;
    elsif p_status = 'refund' then
      update public.driver_subscriptions set revoked_at = now()
        where payment_id = payment.id and revoked_at is null;
    end if;
  end if;
  update public.subscription_payments set status = p_status, method = p_method,
    midtrans_id = p_midtrans_id, verified_at = p_checked,
    paid_at = case when p_status = 'paid' then coalesce(paid_at, now()) else paid_at end,
    activated_at = case when activated then now() else activated_at end
  where id = payment.id;
  insert into public.subscription_payment_events(payment_id,event_type,status,verified,result)
  values (payment.id,p_event,p_status,true,
    case when activated then 'activated' when payment.status = p_status then 'duplicate' else 'updated' end);
  if activated or payment.status <> p_status then
    insert into public.audit_logs(action,target_table,target_id,new_data)
    values ('subscription_payment_verified','subscription_payments',payment.id,
      jsonb_build_object('status',p_status,'environment','sandbox','activated',activated));
  end if;
end;
$$;
revoke all on function public.apply_subscription_payment(text,integer,text,text,text,timestamptz,text) from public, anon, authenticated;
grant execute on function public.apply_subscription_payment(text,integer,text,text,text,timestamptz,text) to service_role;

create table bdg_private.subscription_rollout (
  singleton boolean primary key default true check (singleton),
  enforce_production boolean not null default false
);
insert into bdg_private.subscription_rollout default values;
alter table bdg_private.subscription_rollout enable row level security;
revoke all on bdg_private.subscription_rollout from public, anon, authenticated;

create function bdg_private.subscription_history_allowed() returns boolean
language sql stable security definer set search_path = '' as $$
  select (access ->> 'production_until') is not null or (
    not (select enforce_production from bdg_private.subscription_rollout)
    and not (access ->> 'tester')::boolean
  )
  from (select bdg_private.subscription_access() as access) s;
$$;
revoke all on function bdg_private.subscription_history_allowed() from public, anon;
grant execute on function bdg_private.subscription_history_allowed() to authenticated;

create function public.subscription_history_allowed() returns boolean
language sql stable set search_path = '' as $$ select bdg_private.subscription_history_allowed(); $$;
revoke all on function public.subscription_history_allowed() from public, anon;
grant execute on function public.subscription_history_allowed() to authenticated;

create policy subscription_visits_gate on public.visits as restrictive for select to authenticated
using ((select public.current_role()) is distinct from 'driver' or (select bdg_private.subscription_history_allowed()));
create policy subscription_commission_gate on public.commission_records as restrictive for select to authenticated
using ((select public.current_role()) is distinct from 'driver' or (select bdg_private.subscription_history_allowed()));
create policy subscription_correction_history_gate on public.commission_corrections as restrictive for select to authenticated
using ((select public.current_role()) is distinct from 'driver' or (select bdg_private.subscription_history_allowed()));

CREATE OR REPLACE FUNCTION bdg_private.driver_visit_rows()
 RETURNS TABLE(id uuid, visit_date date, partner_name text, guest_count integer, amount numeric, commission_status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select v.id,v.visit_date,p.name,v.guest_count,c.amount,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end)
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where d.user_id=(select auth.uid()) and (select public.current_role())='driver'
    and (select bdg_private.subscription_history_allowed());
$function$
;
CREATE OR REPLACE FUNCTION bdg_private.list_commission_management()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id,
    'visit_id', case when access.full_details then c.visit_id end,
    'visit_date', case when access.full_details then v.visit_date end,
    'reference_code', case when access.full_details then v.reference_code end,
    'driver', d.name,
    'phone', case when public.current_role() = 'partner_admin' then d.phone else null end, 'linked', d.user_id is not null,
    'partner', p.name, 'amount', c.amount, 'status', c.status, 'paid_at', c.paid_at,
    'corrections', coalesce((select jsonb_agg(to_jsonb(r) order by r.requested_at, r.id)
                             from public.commission_corrections r where r.commission_id = c.id
                               and ((select public.current_role()) <> 'driver' or r.status = 'pending'
                                 or (select bdg_private.subscription_history_allowed()))), '[]'::jsonb)
  ) order by c.created_at desc, c.id), '[]'::jsonb)
  from public.commission_records c
  join public.visits v on v.id = c.visit_id
  join public.drivers d on d.id = c.driver_id
  join public.partners p on p.id = c.partner_id
  cross join (select public.current_role() <> 'driver' or
    bdg_private.subscription_history_allowed() as full_details) access
  where (select auth.uid()) is not null and (
    (select public.current_role()) in ('owner', 'admin_owner')
    or ((select public.current_role()) = 'driver' and d.user_id = (select auth.uid())
      and ((select bdg_private.subscription_history_allowed()) or exists
        (select from public.commission_corrections r where r.commission_id = c.id and r.status = 'pending')))
    or ((select public.current_role()) = 'partner_admin'
        and p.status in ('approved', 'suspended') and public.is_partner_admin(c.partner_id))
  );
$function$
;


create function public.subscription_owner_summary(p_environment text) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  result jsonb;
  bali_now timestamp := now() at time zone 'Asia/Makassar';
begin
  if public.current_role() is distinct from 'owner' or p_environment not in ('sandbox','production') then
    raise exception 'Akses ditolak' using errcode = '42501';
  end if;
  with driver_expiry as (
    select d.id, max(s.ends_at) as ends_at from public.drivers d
      left join public.driver_subscriptions s on s.driver_id = d.id
        and s.environment = p_environment and s.revoked_at is null
      where d.erased_at is null group by d.id
  ), membership as (
    select count(*) filter (where ends_at is null or ends_at <= now()) as free,
      count(*) filter (where ends_at > now()) as active,
      count(*) filter (where ends_at <= now()) as expired
    from driver_expiry
  ), revenue as (
    select count(*) filter (where status in ('creating','pending','challenge')) as pending,
      count(*) filter (where status = 'paid') as paid,
      count(*) filter (where status in ('checkout_failed','deny','cancel','expire','failure')) as failed,
      coalesce(sum(amount) filter (where status = 'paid' and paid_at >= date_trunc('day',bali_now) at time zone 'Asia/Makassar'),0) as today,
      coalesce(sum(amount) filter (where status = 'paid' and paid_at >= date_trunc('month',bali_now) at time zone 'Asia/Makassar'),0) as month,
      coalesce(sum(amount) filter (where status = 'paid' and paid_at >= date_trunc('year',bali_now) at time zone 'Asia/Makassar'),0) as year
    from public.subscription_payments where environment = p_environment
  )
  select to_jsonb(membership) || to_jsonb(revenue) into result from membership cross join revenue;
  return result;
end;
$$;
revoke all on function public.subscription_owner_summary(text) from public, anon;
grant execute on function public.subscription_owner_summary(text) to authenticated;

CREATE OR REPLACE FUNCTION bdg_private.subscription_sandbox_visit_rows()
 RETURNS TABLE(id uuid, visit_date date, partner_name text, guest_count integer, amount numeric, commission_status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select v.id,v.visit_date,p.name,v.guest_count,c.amount,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end)
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where d.user_id=(select auth.uid()) and (select public.current_role())='driver'
    and (select (access ->> 'tester')::boolean and (access ->> 'sandbox_until') is not null
      from (select bdg_private.subscription_access() as access) s);
$function$
;
revoke all on function bdg_private.subscription_sandbox_visit_rows() from public, anon;
grant execute on function bdg_private.subscription_sandbox_visit_rows() to authenticated;

create function public.subscription_sandbox_visit_rows()
returns table(id uuid, visit_date date, partner_name text, guest_count integer, amount numeric, commission_status text)
language sql stable set search_path = '' as $$ select * from bdg_private.subscription_sandbox_visit_rows(); $$;
revoke all on function public.subscription_sandbox_visit_rows() from public, anon;
grant execute on function public.subscription_sandbox_visit_rows() to authenticated;
