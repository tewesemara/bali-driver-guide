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
           (d.erased_at is not null or d.status = 'Tidak Aktif') as driver_archive_eligible,
           coalesce(r.new_amount,c.amount) as effective_amount
    from public.visits v join public.partners p on p.id=v.partner_id
    join public.drivers d on d.id=v.driver_id
    left join public.commission_records c on c.visit_id=v.id
    left join lateral (
      select new_amount from public.commission_corrections correction
      where c.status='paid' and correction.commission_id=c.id and correction.status='approved'
        and correction.requested_at>=c.paid_at and correction.decided_at is not null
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
  ), visit_details as (select visit_date,reference_code,driver,driver_phone,guest_count,case when no_commission_at is not null then 0 else effective_amount end as effective_amount,case when no_commission_at is not null then 'no_commission' else status end as status from activity where visit_date between p_start and p_end and actor_role='partner_admin'), payments as (
    select (paid_at at time zone 'Asia/Makassar')::date as date,partner,driver,case when actor_role='partner_admin' then driver_phone else null end as driver_phone,amount,
           effective_amount-amount as correction,
           case when actor_role = 'owner' and driver_archive_eligible then id end as owner_delete_id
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
$function$;

create function bdg_private.delete_archived_commission(p_id uuid, p_confirmation text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  payment public.commission_records%rowtype;
begin
  if actor is null or public.current_role() is distinct from 'owner' then
    raise exception 'Hanya Owner yang dapat menghapus komisi arsip';
  end if;
  if p_confirmation is distinct from 'HAPUS' then
    raise exception 'Konfirmasi penghapusan tidak benar';
  end if;

  select c.* into payment from public.commission_records c
  join public.drivers d on d.id = c.driver_id
  where c.id = p_id and c.status = 'paid'
    and (d.erased_at is not null or d.status = 'Tidak Aktif')
  for update of c, d;
  if not found then
    raise exception 'Pembayaran tidak tersedia atau Driver tidak memenuhi syarat penghapusan';
  end if;

  delete from public.commission_corrections where commission_id = payment.id;
  delete from public.commission_records where id = payment.id;
  insert into public.audit_logs(actor_id, partner_id, action, target_table, target_id, new_data)
  values (actor, payment.partner_id, 'owner_delete_archived_commission', 'commission_records', payment.id,
    jsonb_build_object('visit_id', payment.visit_id));
end;
$$;

create function public.delete_archived_commission(p_id uuid, p_confirmation text)
returns void language sql security invoker set search_path = '' as $$
  select bdg_private.delete_archived_commission(p_id, p_confirmation);
$$;

revoke all on function bdg_private.delete_archived_commission(uuid,text),
  public.delete_archived_commission(uuid,text) from public, anon, authenticated;
grant execute on function bdg_private.delete_archived_commission(uuid,text),
  public.delete_archived_commission(uuid,text) to authenticated;
