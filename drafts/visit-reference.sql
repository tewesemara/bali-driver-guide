alter table public.visits add column reference_code text;
alter table public.visits add constraint visit_reference_valid check (reference_code is null or (length(reference_code) between 1 and 100 and reference_code=btrim(reference_code)));
create unique index visit_reference_daily_unique on public.visits(partner_id,visit_date,lower(reference_code)) where reference_code is not null;
CREATE OR REPLACE FUNCTION bdg_private.record_partner_visit_with_reference(p_partner_id uuid, p_driver_id uuid, p_request_id uuid, p_guest_count integer, p_guest_origin text, p_accommodation text, p_notes text, p_amount numeric, p_reference_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  saved_id uuid;
begin
  if actor is null or public.current_role() is distinct from 'partner_admin'
    or not public.is_partner_admin(p_partner_id) then
    raise exception 'Akses ditolak';
  end if;
  perform 1 from public.partners where id=p_partner_id and status='approved' for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if p_request_id is null or p_guest_count is null or p_guest_count < 1
     or nullif(btrim(p_guest_origin), '') is null or length(btrim(p_guest_origin)) > 200
     or nullif(btrim(p_accommodation), '') is null or length(btrim(p_accommodation)) > 200
     or length(p_notes) > 500 or length(btrim(p_reference_code)) > 100 then
    raise exception 'Data kunjungan tidak valid';
  end if;
  if p_amount is not null and
     (p_amount < 0 or p_amount > 999999999999 or p_amount <> round(p_amount, 2)) then
    raise exception 'Nominal komisi tidak valid';
  end if;
  insert into public.visits(partner_id, driver_id, recorded_by, visit_date, guest_count,
                            guest_origin, accommodation, notes, request_id, reference_code)
  values(p_partner_id,p_driver_id,actor,(now() at time zone 'Asia/Makassar')::date,p_guest_count,
         btrim(p_guest_origin),btrim(p_accommodation),nullif(btrim(p_notes),''),p_request_id,nullif(btrim(p_reference_code),''))
  on conflict (partner_id, request_id) do nothing returning id into saved_id;
  if saved_id is null then
    select id into saved_id from public.visits where partner_id=p_partner_id
      and request_id=p_request_id and recorded_by=actor;
    if not found then raise exception 'Permintaan kunjungan tidak tersedia'; end if;
    return saved_id;
  end if;
  if p_amount is not null then
    insert into public.commission_records(visit_id,partner_id,driver_id,amount,notes)
    values(saved_id,p_partner_id,p_driver_id,p_amount,nullif(btrim(p_notes),''));
  end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
  values(actor,p_partner_id,'record_partner_visit','visits',saved_id,
         jsonb_build_object('driver_id',p_driver_id,'guest_count',p_guest_count,'amount',p_amount));
  return saved_id;
exception when unique_violation then
  if exists(select 1 from public.visits where partner_id=p_partner_id and visit_date=(now() at time zone 'Asia/Makassar')::date and lower(reference_code)=lower(btrim(p_reference_code))) then raise exception 'Kode Referensi sudah digunakan hari ini. Gunakan kode berbeda.'; end if;
  raise;
end;
$function$
;
revoke all on function bdg_private.record_partner_visit_with_reference(uuid,uuid,uuid,integer,text,text,text,numeric,text) from public,anon,authenticated; grant execute on function bdg_private.record_partner_visit_with_reference(uuid,uuid,uuid,integer,text,text,text,numeric,text) to authenticated;
CREATE OR REPLACE FUNCTION bdg_private.partner_visit_rows_with_reference(p_partner_id uuid)
 RETURNS TABLE(id uuid, visit_date date, created_at timestamp with time zone, driver_name text, driver_phone text, guest_count integer, guest_origin text, accommodation text, notes text, commission_status text, reference_code text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select v.id,v.visit_date,v.created_at,d.name,d.phone,v.guest_count,v.guest_origin,v.accommodation,v.notes,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end),v.reference_code
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where v.partner_id=p_partner_id and p.status='approved'
    and (select auth.uid()) is not null and (select public.current_role())='partner_admin'
    and (select public.is_partner_admin(p_partner_id));
$function$
;
revoke all on function bdg_private.partner_visit_rows_with_reference(uuid) from public,anon,authenticated; grant execute on function bdg_private.partner_visit_rows_with_reference(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.record_partner_visit_with_reference(p_partner_id uuid, p_driver_id uuid, p_request_id uuid, p_guest_count integer, p_guest_origin text, p_accommodation text, p_notes text, p_amount numeric, p_reference_code text)
 RETURNS uuid
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  select bdg_private.record_partner_visit_with_reference(p_partner_id,p_driver_id,p_request_id,p_guest_count,
                                         p_guest_origin,p_accommodation,p_notes,p_amount,p_reference_code);
$function$
;
revoke all on function public.record_partner_visit_with_reference(uuid,uuid,uuid,integer,text,text,text,numeric,text) from public,anon,authenticated; grant execute on function public.record_partner_visit_with_reference(uuid,uuid,uuid,integer,text,text,text,numeric,text) to authenticated;
CREATE OR REPLACE FUNCTION public.partner_visit_rows_with_reference(p_partner_id uuid)
 RETURNS TABLE(id uuid, visit_date date, created_at timestamp with time zone, driver_name text, driver_phone text, guest_count integer, guest_origin text, accommodation text, notes text, commission_status text, reference_code text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select * from bdg_private.partner_visit_rows_with_reference(p_partner_id);
$function$
;
revoke all on function public.partner_visit_rows_with_reference(uuid) from public,anon,authenticated; grant execute on function public.partner_visit_rows_with_reference(uuid) to authenticated;
CREATE OR REPLACE FUNCTION bdg_private.list_commission_management()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'visit_id', c.visit_id, 'visit_date', v.visit_date, 'reference_code', v.reference_code, 'driver', d.name,
    'phone', case when public.current_role() = 'partner_admin' then d.phone else null end, 'linked', d.user_id is not null,
    'partner', p.name, 'amount', c.amount, 'status', c.status, 'paid_at', c.paid_at,
    'corrections', coalesce((select jsonb_agg(to_jsonb(r) order by r.requested_at, r.id)
                             from public.commission_corrections r where r.commission_id = c.id), '[]'::jsonb)
  ) order by c.created_at desc, c.id), '[]'::jsonb)
  from public.commission_records c
  join public.visits v on v.id = c.visit_id
  join public.drivers d on d.id = c.driver_id
  join public.partners p on p.id = c.partner_id
  where (select auth.uid()) is not null and (
    (select public.current_role()) in ('owner', 'admin_owner')
    or ((select public.current_role()) = 'driver' and d.user_id = (select auth.uid()))
    or ((select public.current_role()) = 'partner_admin'
        and p.status in ('approved', 'suspended') and public.is_partner_admin(c.partner_id))
  );
$function$
;
CREATE OR REPLACE FUNCTION bdg_private.operational_report(p_start date, p_end date, p_period text, p_partner_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor_role text := public.current_role();
  report jsonb;
begin
  if auth.uid() is null or coalesce(actor_role,'') not in ('owner','admin_owner','partner_admin')
     or (actor_role='partner_admin' and (p_partner_id is null or not public.is_partner_admin(p_partner_id))) then
    raise exception 'Akses ditolak';
  end if;
  if p_start is null or p_end is null or p_start > p_end or p_end-p_start > 3660
     or p_period is null or p_period not in ('day','month','year') then
    raise exception 'Rentang laporan tidak valid';
  end if;
  with activity as (
    select v.visit_date,v.reference_code,v.guest_count,v.no_commission_at,p.name as partner,d.name as driver,d.id as driver_id,d.phone as driver_phone,
           c.id,c.amount,c.status,c.paid_at,
           coalesce(r.new_amount,c.amount) as effective_amount
    from public.visits v join public.partners p on p.id=v.partner_id
    join public.drivers d on d.id=v.driver_id
    left join public.commission_records c on c.visit_id=v.id
    left join lateral (
      select new_amount from public.commission_corrections correction
      where c.status='paid' and correction.commission_id=c.id and correction.status='approved'
        and correction.requested_at>=c.paid_at and correction.decided_by is not null
      order by correction.decided_at desc nulls last,correction.id desc limit 1
    ) r on true
    where (p_partner_id is null or v.partner_id=p_partner_id)
      and (actor_role<>'partner_admin' or p.status='approved')
      and (v.visit_date between p_start and p_end
        or (c.paid_at at time zone 'Asia/Makassar')::date between p_start and p_end)
  ), series as (
    select to_char(date_trunc(p_period,visit_date::timestamp),
           case p_period when 'day' then 'YYYY-MM-DD' when 'month' then 'YYYY-MM' else 'YYYY' end) as period,
      count(*) as visits,sum(guest_count) as guests,
      count(*) filter(where id is null and no_commission_at is null) as undetermined,
      count(*) filter(where no_commission_at is not null) as no_commission,
      coalesce(sum(effective_amount) filter(where status in ('pending','approved','paid')),0) as commission,
      coalesce(sum(amount) filter(where status in ('pending','approved')),0) as unpaid,
      coalesce(sum(amount) filter(where status='paid'),0) as paid,
      coalesce(sum(effective_amount-amount) filter(where status='paid'),0) as corrections
    from activity where visit_date between p_start and p_end group by 1
  ), driver_series as (
    select to_char(date_trunc(p_period,visit_date::timestamp),case p_period when 'day' then 'YYYY-MM-DD' when 'month' then 'YYYY-MM' else 'YYYY' end) as period,
      driver_id,driver,driver_phone,count(*) as visits,sum(guest_count) as guests,
      count(*) filter(where no_commission_at is not null) as no_commission,
      coalesce(sum(effective_amount) filter(where status in ('pending','approved','paid')),0) as commission,
      coalesce(sum(amount) filter(where status in ('pending','approved')),0) as unpaid,
      coalesce(sum(amount) filter(where status='paid'),0) as paid,
      coalesce(sum(effective_amount-amount) filter(where status='paid'),0) as corrections
    from activity where visit_date between p_start and p_end and actor_role='partner_admin' group by 1,2,3,4
  ), visit_details as (select visit_date,reference_code,driver,driver_phone,guest_count,effective_amount,status from activity where visit_date between p_start and p_end and actor_role='partner_admin'), payments as (
    select (paid_at at time zone 'Asia/Makassar')::date as date,partner,driver,case when actor_role='partner_admin' then driver_phone else null end as driver_phone,amount,
           effective_amount-amount as correction
    from activity where status='paid' and (paid_at at time zone 'Asia/Makassar')::date between p_start and p_end
  )
  select jsonb_build_object(
    'series',coalesce((select jsonb_agg(to_jsonb(series) order by period) from series),'[]'::jsonb),
    'driver_series',coalesce((select jsonb_agg(to_jsonb(driver_series) order by period,driver,driver_id) from driver_series),'[]'::jsonb),
    'visit_details',coalesce((select jsonb_agg(to_jsonb(visit_details) order by visit_date,reference_code,driver) from visit_details),'[]'::jsonb),
    'payments',coalesce((select jsonb_agg(to_jsonb(payments) order by date,partner,driver) from payments),'[]'::jsonb)
  ) into report;
  return report;
end;
$function$
;
