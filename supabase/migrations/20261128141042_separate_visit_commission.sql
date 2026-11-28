alter table public.visits
  add column request_id uuid,
  add column no_commission_at timestamptz,
  add constraint visits_partner_request_unique unique (partner_id, request_id);

create function bdg_private.record_partner_visit(
  p_partner_id uuid, p_driver_id uuid, p_request_id uuid, p_guest_count integer,
  p_guest_origin text, p_accommodation text, p_notes text, p_amount numeric
) returns uuid language plpgsql security definer set search_path = '' as $$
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
     or length(p_notes) > 500 then
    raise exception 'Data kunjungan tidak valid';
  end if;
  if p_amount is not null and
     (p_amount < 0 or p_amount > 999999999999 or p_amount <> round(p_amount, 2)) then
    raise exception 'Nominal komisi tidak valid';
  end if;
  insert into public.visits(partner_id, driver_id, recorded_by, visit_date, guest_count,
                            guest_origin, accommodation, notes, request_id)
  values(p_partner_id,p_driver_id,actor,(now() at time zone 'Asia/Makassar')::date,p_guest_count,
         btrim(p_guest_origin),btrim(p_accommodation),nullif(btrim(p_notes),''),p_request_id)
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
end;
$$;

create function bdg_private.set_visit_commission(p_visit_id uuid, p_amount numeric, p_no_commission boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  visit public.visits%rowtype;
begin
  if actor is null or public.current_role() is distinct from 'partner_admin' then
    raise exception 'Akses ditolak';
  end if;
  select * into visit from public.visits
  where id=p_visit_id and public.is_partner_admin(partner_id) for update;
  if not found then raise exception 'Kunjungan tidak tersedia'; end if;
  perform 1 from public.partners where id=visit.partner_id and status='approved' for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if visit.no_commission_at is not null
     or exists (select 1 from public.commission_records where visit_id=p_visit_id) then
    raise exception 'Komisi sudah ditentukan';
  end if;
  if p_no_commission is null or (p_no_commission and p_amount is not null)
     or (not p_no_commission and (p_amount is null or p_amount < 0 or p_amount > 999999999999
                                 or p_amount <> round(p_amount, 2))) then
    raise exception 'Pilih Tidak Ada Komisi atau masukkan nominal yang valid';
  end if;
  if p_no_commission then
    update public.visits set no_commission_at=now() where id=p_visit_id;
  else
    insert into public.commission_records(visit_id,partner_id,driver_id,amount)
    values(visit.id,visit.partner_id,visit.driver_id,p_amount);
  end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,old_data,new_data)
  values(actor,visit.partner_id,'set_visit_commission','visits',p_visit_id,
         '{"status":"undetermined"}',
         jsonb_build_object('status',case when p_no_commission then 'no_commission' else 'pending' end,'amount',p_amount));
end;
$$;

create function public.record_partner_visit(
  p_partner_id uuid, p_driver_id uuid, p_request_id uuid, p_guest_count integer,
  p_guest_origin text, p_accommodation text, p_notes text, p_amount numeric
) returns uuid language sql security invoker set search_path = '' as $$
  select bdg_private.record_partner_visit(p_partner_id,p_driver_id,p_request_id,p_guest_count,
                                         p_guest_origin,p_accommodation,p_notes,p_amount);
$$;

create function public.set_visit_commission(p_visit_id uuid,p_amount numeric,p_no_commission boolean)
returns void language sql security invoker set search_path = '' as $$
  select bdg_private.set_visit_commission(p_visit_id,p_amount,p_no_commission);
$$;

revoke all on function
  public.record_partner_visit(uuid,uuid,uuid,integer,text,text,text,numeric),
  public.set_visit_commission(uuid,numeric,boolean),
  bdg_private.record_partner_visit(uuid,uuid,uuid,integer,text,text,text,numeric),
  bdg_private.set_visit_commission(uuid,numeric,boolean) from public, anon, authenticated;
grant execute on function
  public.record_partner_visit(uuid,uuid,uuid,integer,text,text,text,numeric),
  public.set_visit_commission(uuid,numeric,boolean),
  bdg_private.record_partner_visit(uuid,uuid,uuid,integer,text,text,text,numeric),
  bdg_private.set_visit_commission(uuid,numeric,boolean) to authenticated;

create function bdg_private.partner_visit_rows(p_partner_id uuid)
returns table(id uuid, visit_date date, created_at timestamptz, driver_name text, guest_count integer,
              guest_origin text, accommodation text, notes text, commission_status text)
language sql stable security definer set search_path = '' as $$
  select v.id,v.visit_date,v.created_at,d.name,v.guest_count,v.guest_origin,v.accommodation,v.notes,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end)
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where v.partner_id=p_partner_id and p.status='approved'
    and (select auth.uid()) is not null and (select public.current_role())='partner_admin'
    and (select public.is_partner_admin(p_partner_id));
$$;
create function public.partner_visit_rows(p_partner_id uuid)
returns table(id uuid, visit_date date, created_at timestamptz, driver_name text, guest_count integer,
              guest_origin text, accommodation text, notes text, commission_status text)
language sql stable security invoker set search_path = '' as $$
  select * from bdg_private.partner_visit_rows(p_partner_id);
$$;
revoke all on function public.partner_visit_rows(uuid), bdg_private.partner_visit_rows(uuid) from public, anon, authenticated;
grant execute on function public.partner_visit_rows(uuid), bdg_private.partner_visit_rows(uuid) to authenticated;

create function bdg_private.audit_commission_correction()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  partner uuid;
  action_name text;
begin
  select partner_id into partner from public.commission_records where id=new.commission_id;
  action_name := case when tg_op='INSERT' and new.status='pending' then 'request_commission_correction'
                      when tg_op='INSERT' then 'edit_unpaid_commission'
                      when new.status='approved' then 'approve_commission_correction'
                      else 'reject_commission_correction' end;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,old_data,new_data)
  values(auth.uid(),partner,action_name,'commission_corrections',new.id,
    jsonb_build_object('amount',new.old_amount),
    jsonb_build_object('commission_id',new.commission_id,'amount',new.new_amount,
                       'status',new.status,'reason',new.reason));
  return new;
end;
$$;
revoke all on function bdg_private.audit_commission_correction() from public, anon, authenticated;
create trigger audit_commission_correction
after insert or update of status on public.commission_corrections
for each row execute function bdg_private.audit_commission_correction();

create function bdg_private.driver_visit_rows()
returns table(id uuid, visit_date date, partner_name text, guest_count integer, amount numeric, commission_status text)
language sql stable security definer set search_path = '' as $$
  select v.id,v.visit_date,p.name,v.guest_count,c.amount,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end)
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where d.user_id=(select auth.uid()) and (select public.current_role())='driver';
$$;
create function public.driver_visit_rows()
returns table(id uuid, visit_date date, partner_name text, guest_count integer, amount numeric, commission_status text)
language sql stable security invoker set search_path = '' as $$
  select * from bdg_private.driver_visit_rows();
$$;
revoke all on function public.driver_visit_rows(), bdg_private.driver_visit_rows() from public, anon, authenticated;
grant execute on function public.driver_visit_rows(), bdg_private.driver_visit_rows() to authenticated;

create function bdg_private.operational_report(p_start date,p_end date,p_period text,p_partner_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
    select v.visit_date,v.guest_count,v.no_commission_at,p.name as partner,d.name as driver,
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
  ), payments as (
    select (paid_at at time zone 'Asia/Makassar')::date as date,partner,driver,amount,
           effective_amount-amount as correction
    from activity where status='paid' and (paid_at at time zone 'Asia/Makassar')::date between p_start and p_end
  )
  select jsonb_build_object(
    'series',coalesce((select jsonb_agg(to_jsonb(series) order by period) from series),'[]'::jsonb),
    'payments',coalesce((select jsonb_agg(to_jsonb(payments) order by date,partner,driver) from payments),'[]'::jsonb)
  ) into report;
  return report;
end;
$$;
create function public.operational_report(p_start date,p_end date,p_period text,p_partner_id uuid default null)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select bdg_private.operational_report(p_start,p_end,p_period,p_partner_id);
$$;
revoke all on function public.operational_report(date,date,text,uuid), bdg_private.operational_report(date,date,text,uuid) from public, anon, authenticated;
grant execute on function public.operational_report(date,date,text,uuid), bdg_private.operational_report(date,date,text,uuid) to authenticated;

create or replace function bdg_private.list_commission_management()
returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'visit_id', c.visit_id, 'visit_date', v.visit_date, 'driver', d.name,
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
$$;
