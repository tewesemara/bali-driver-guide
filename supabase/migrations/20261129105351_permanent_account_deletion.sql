-- Keep the referential and financial rows while removing the subject's identity.
alter table public.drivers add column erased_at timestamptz;
alter table public.partners add column erased_at timestamptz;
alter table public.drivers alter column phone drop not null;
alter table public.visits alter column recorded_by drop not null;
alter table public.commission_corrections alter column requested_by drop not null;
alter table public.driver_phone_requests alter column actor_id drop not null;

create or replace function public.validate_driver_whatsapp()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.erased_at is not null and new.phone is null then return new; end if;
  if new.phone is null or trim(new.phone)='' then raise exception 'Nomor WhatsApp wajib diisi'; end if;
  new.phone:=public.normalize_whatsapp(new.phone);
  return new;
end;
$$;

create function bdg_private.guard_erased_subject()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
  if tg_op='UPDATE' and old.erased_at is not null then
    raise exception 'Identitas ini telah dihapus.';
  end if;
  if new.erased_at is not null and current_user is distinct from (
    select pg_get_userbyid(proowner) from pg_proc
      where oid='bdg_private.erase_bdg_account(text,uuid,uuid,text)'::regprocedure
  ) then raise exception 'Gunakan fungsi Hapus Permanen.'; end if;
  return new;
end;
$$;
revoke all on function bdg_private.guard_erased_subject() from public,anon,authenticated;

create function bdg_private.erase_bdg_account(
  p_kind text, p_target uuid, p_operation uuid, p_confirmation text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  perform_delete boolean := p_confirmation is not null;
  account_ids uuid[] := '{}';
  subjects uuid[];
  affected uuid[];
  emails text[];
  phones text[];
  account_id uuid;
  account_role text;
  driver_record public.drivers%rowtype;
  partner_record public.partners%rowtype;
  visit_count bigint := 0;
  commission_count bigint := 0;
  unpaid_count bigint := 0;
  correction_count bigint := 0;
  booking_count bigint := 0;
  reference_count bigint := 0;
  claim_count bigint;
  phone_count bigint;
  invite_count bigint;
  file_count bigint := 0;
  result jsonb;
  blocked text;
  archive_subject boolean := false;
  retry_proof text;
begin
  if not exists(select 1 from public.profiles where id=actor and role='owner') then
    raise exception using errcode='42501',message='Hanya Owner yang dapat menghapus permanen.';
  end if;
  if p_target is null or p_operation is null or p_kind is null or p_kind not in ('partner','admin_owner','driver')
     or (perform_delete and p_confirmation<>'HAPUS') then
    raise exception 'Target atau konfirmasi penghapusan tidak valid.';
  end if;
  if perform_delete then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('erase-bdg:'||p_operation::text,0));
    retry_proof:=md5(p_operation::text||':'||p_target::text);
    select new_data into result from public.audit_logs
      where action='erase_bdg_account' and actor_id=actor and target_id=p_operation;
    if found then
      if result->>'kind' is distinct from p_kind or result->>'target_proof' is distinct from retry_proof then
        raise exception 'ID operasi sudah digunakan untuk target lain.';
      end if;
      return result-'target_proof';
    end if;
  end if;

  if p_kind='partner' then
    select * into partner_record from public.partners where id=p_target and erased_at is null for update;
    if not found then raise exception 'Mitra tidak ditemukan.'; end if;
    select coalesce(array_agg(distinct user_id order by user_id),'{}') into account_ids
      from public.partner_users where partner_id=p_target;
    if exists(select 1 from bdg_private.partner_onboarding a
      where (a.partner_id=p_target or a.existing_partner_id=p_target)
        and a.user_id is not null and not(a.user_id=any(account_ids))) then
      blocked := 'Tautan akun Mitra perlu diperiksa.';
    end if;
  elsif p_kind='driver' then
    select * into driver_record from public.drivers where id=p_target and erased_at is null for update;
    if not found then raise exception 'Driver tidak ditemukan.'; end if;
    if driver_record.user_id is not null then account_ids:=array[driver_record.user_id]; end if;
    if nullif(btrim(driver_record.vehicle_doc_url),'') is not null then file_count:=1; end if;
  else
    if p_target=actor then raise exception 'Akun Owner tidak dapat dihapus.'; end if;
    account_ids:=array[p_target];
  end if;

  foreach account_id in array account_ids loop
    perform 1 from auth.users where id=account_id for update;
    if not found then raise exception 'Akun login tidak ditemukan.'; end if;
    select role into account_role from public.profiles where id=account_id for update;
    if account_id=actor or account_role='owner' or not coalesce(
      case p_kind
        when 'partner' then account_role='partner_admin' or (account_role='user' and exists (
          select 1 from public.partner_users where partner_id=p_target and user_id=account_id and role='partner_staff'
        ))
        when 'driver' then account_role='driver'
        else account_role='admin_owner' or (account_role='user' and (
          exists(select 1 from bdg_private.admin_owner_invites where user_id=account_id and activated_at is null)
          or exists(select 1 from bdg_private.admin_owner_management where user_id=account_id and revoked_at is not null)
        ))
      end,false) then raise exception 'Jenis akun tidak sesuai atau akun dilindungi.'; end if;
    if exists(select 1 from public.partner_users where user_id=account_id
        and (p_kind<>'partner' or partner_id<>p_target or role not in ('partner_admin','partner_staff')))
       or exists(select 1 from public.drivers where user_id=account_id and (p_kind<>'driver' or id<>p_target))
       or exists(select 1 from public.guides where user_id=account_id)
       or (p_kind<>'admin_owner' and (
         exists(select 1 from bdg_private.admin_owner_invites where user_id=account_id)
         or exists(select 1 from bdg_private.admin_owner_management where user_id=account_id)
       ))
       or (p_kind<>'partner' and exists(select 1 from bdg_private.partner_onboarding where user_id=account_id)) then
      blocked := 'Akun masih terkait dengan akses pengguna lain.';
    end if;
  end loop;
  select coalesce(array_agg(distinct lower(email)) filter(where email is not null),'{}') into emails
    from (select email::text from auth.users where id=any(account_ids)
      union select email from public.profiles where id=any(account_ids)) addresses;
  select coalesce(array_agg(distinct phone) filter(where phone is not null),'{}') into phones
    from (select whatsapp as phone from public.profiles where id=any(account_ids)
      union select driver_record.phone where p_kind='driver') numbers;
  if to_regclass('storage.objects') is not null then
    execute 'select count(*) from storage.objects where owner=any($1) or owner_id=any($2)'
      into reference_count using account_ids,array(select unnest(account_ids)::text);
    file_count:=file_count+reference_count;
  end if;
  select count(*) into visit_count from public.visits
    where (p_kind='partner' and partner_id=p_target) or (p_kind='driver' and driver_id=p_target)
      or recorded_by=any(account_ids);
  select count(*),count(*) filter(where status in ('pending','approved'))
    into commission_count,unpaid_count from public.commission_records
    where (p_kind='partner' and partner_id=p_target) or (p_kind='driver' and driver_id=p_target)
      or approved_by=any(account_ids) or paid_by=any(account_ids);
  select count(*) into correction_count from public.commission_corrections corr
    where requested_by=any(account_ids) or decided_by=any(account_ids) or exists(
      select 1 from public.commission_records c where c.id=corr.commission_id and
      ((p_kind='partner' and c.partner_id=p_target) or (p_kind='driver' and c.driver_id=p_target))
    );
  select count(*) into booking_count from public.bookings where p_kind='driver' and driver_id=p_target;
  file_count:=file_count+(select count(*) from public.commission_records
    where nullif(btrim(payment_proof_url),'') is not null
      and ((p_kind='partner' and partner_id=p_target) or (p_kind='driver' and driver_id=p_target)));
  archive_subject:=p_kind in ('partner','driver') and visit_count+commission_count+correction_count+booking_count>0;
  if file_count>0 then blocked:='Ada dokumen terkait yang memerlukan pemeriksaan penyimpanan sebelum penghapusan.'; end if;

  subjects:=account_ids||p_target;
  select coalesce(array_agg(id),'{}'),count(*) into affected,claim_count from public.driver_claims
    where user_id=any(account_ids) or (p_kind='driver' and driver_id=p_target);
  subjects:=subjects||affected;
  select coalesce(array_agg(id),'{}'),count(*) into affected,phone_count from public.driver_phone_requests
    where (p_kind='driver' and driver_id=p_target) or (p_kind='partner' and partner_id=p_target);
  subjects:=subjects||affected;
  select (select count(*) from bdg_private.admin_owner_invites where user_id=any(account_ids)
      or (user_id is null and email=any(emails)))
    +(select count(*) from bdg_private.partner_onboarding where user_id=any(account_ids)
      or (p_kind='partner' and (partner_id=p_target or existing_partner_id=p_target))
      or (user_id is null and email=any(emails))) into invite_count;
  result:=jsonb_build_object('kind',p_kind,'accounts',cardinality(account_ids),'target_rows',case when p_kind='admin_owner' then 0 else 1 end,
    'memberships',(select count(*) from public.partner_users where p_kind='partner' and partner_id=p_target),
    'requests',claim_count+phone_count,'invitations',invite_count,'visits',visit_count,'commissions',commission_count,
    'unpaid',unpaid_count,'corrections',correction_count,'bookings',booking_count,'files',file_count,'blocked',blocked,'archived',archive_subject);
  if not perform_delete then
    return result || jsonb_build_object('email',coalesce(
      nullif(array_to_string(emails,', '),''),partner_record.email));
  end if;
  if blocked is not null then raise exception '%',blocked; end if;

  -- Retain the audit event and time while removing identifying payloads.
  update public.audit_logs set old_data=null,new_data=null
    where target_id=any(subjects) or (p_kind='partner' and partner_id=p_target);
  update auth.audit_log_entries set payload=null
    where payload->>'actor_id'=any(array(select unnest(account_ids)::text))
       or payload->>'actor_username'=any(emails)
       or payload->'traits'->>'user_id'=any(array(select unnest(account_ids)::text))
       or payload->'traits'->>'user_email'=any(emails);
  delete from bdg_private.driver_signup_limits
    where bucket in (select 'email:'||md5(unnest(emails)))
       or bucket in (select 'phone:'||md5(unnest(phones)));
  delete from bdg_private.admin_owner_management where user_id=any(account_ids);
  delete from bdg_private.admin_owner_invites where user_id is null and email=any(emails);
  delete from bdg_private.partner_onboarding where user_id is null and email=any(emails);
  -- Unlink actors without deleting financial or operational events.
  update public.visits set recorded_by=null where recorded_by=any(account_ids);
  update public.commission_records set approved_by=null where approved_by=any(account_ids);
  update public.commission_records set paid_by=null where paid_by=any(account_ids);
  update public.commission_corrections set requested_by=null,reason='Identitas dihapus'
    where requested_by=any(account_ids);
  update public.commission_records set notes=null where notes is not null
    and ((p_kind='partner' and partner_id=p_target) or (p_kind='driver' and driver_id=p_target));
  update public.commission_corrections r set reason='Identitas dihapus'
    where exists(select 1 from public.commission_records c where c.id=r.commission_id
        and ((p_kind='partner' and c.partner_id=p_target) or (p_kind='driver' and c.driver_id=p_target)));
  update public.commission_corrections set decided_by=null where decided_by=any(account_ids);
  update public.driver_phone_requests set actor_id=null where actor_id=any(account_ids);
  update public.partners set approved_by=null where approved_by=any(account_ids);
  update public.partners set created_by=null where created_by=any(account_ids);
  update public.partner_users set created_by=null where created_by=any(account_ids);
  update bdg_private.admin_owner_management set requested_by=null where requested_by=any(account_ids);

  if p_kind='partner' then
    delete from public.driver_phone_requests where partner_id=p_target;
    delete from public.partner_users where partner_id=p_target;
    delete from bdg_private.partner_onboarding where partner_id=p_target or existing_partner_id=p_target;
    if archive_subject then
      update public.visits set notes=null,reference_code=null where partner_id=p_target;
      update public.partners set name='Mitra Terhapus',address=null,kabupaten=null,contact_name=null,
        phone=null,email=null,created_by=null,approved_by=null,approved_at=null,status='suspended',erased_at=now()
        where id=p_target;
    else
      delete from public.partners where id=p_target;
    end if;
  elsif p_kind='driver' then
    if archive_subject then
      delete from public.driver_claims where driver_id=p_target;
      delete from public.driver_phone_requests where driver_id=p_target;
      update public.visits set notes=null,reference_code=null where driver_id=p_target;
      update public.drivers set name='Driver Terhapus',phone=null,user_id=null,address=null,license_no=null,
        vehicle_type=null,plate_no=null,vehicle_capacity=null,rate=null,vehicle_doc_url=null,vehicle_doc_expiry=null,
        kabupaten=null,jumlah_tamu=null,asal_tamu=null,tamu_menginap_di=null,status='Menunggu',erased_at=now()
        where id=p_target;
    else
      delete from public.drivers where id=p_target;
    end if;
  end if;
  delete from auth.users where id=any(account_ids);
  insert into public.audit_logs(actor_id,action,target_table,target_id,new_data)
    values(actor,'erase_bdg_account','erasure',p_operation,result||jsonb_build_object('target_proof',retry_proof));
  return result;
exception when foreign_key_violation then
  raise exception 'Data dirujuk oleh catatan lain. Penghapusan dibatalkan.';
end;
$$;

create function public.erase_bdg_account(
  p_kind text,p_target uuid,p_operation uuid,p_confirmation text default null
) returns jsonb language sql security invoker set search_path='' as $$
  select bdg_private.erase_bdg_account(p_kind,p_target,p_operation,p_confirmation);
$$;
revoke all on function public.erase_bdg_account(text,uuid,uuid,text),bdg_private.erase_bdg_account(text,uuid,uuid,text)
  from public,anon,authenticated;
grant execute on function public.erase_bdg_account(text,uuid,uuid,text),bdg_private.erase_bdg_account(text,uuid,uuid,text)
  to authenticated;

create trigger bdg_guard_erased_driver before insert or update on public.drivers
  for each row execute function bdg_private.guard_erased_subject();
create trigger bdg_guard_erased_partner before insert or update on public.partners
  for each row execute function bdg_private.guard_erased_subject();

revoke delete on public.drivers from public,anon,authenticated;
revoke execute on function public.owner_delete_partner(uuid),bdg_private.owner_delete_partner(uuid) from authenticated;

-- Recorded decisions remain valid after an actor's identity is removed.
CREATE OR REPLACE FUNCTION bdg_private.activity_report(p_year integer, p_period text, p_partner_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(period text, visits bigint, guests bigint, commission numeric, paid numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor_role text := public.current_role();
  first_day date;
  last_day date;
begin
  if auth.uid() is null or actor_role is null
     or actor_role not in ('owner', 'admin_owner', 'partner_admin') then
    raise exception 'Akses ditolak';
  end if;
  if actor_role = 'partner_admin' and (p_partner_id is null or not public.is_partner_admin(p_partner_id)) then
    raise exception 'Akses ditolak';
  end if;
  if p_year is null or p_year not between 1900 and 9998
     or p_period is null or p_period not in ('day', 'month', 'year') then
    raise exception 'Periode tidak valid';
  end if;
  first_day := make_date(p_year, 1, 1);
  last_day := make_date(p_year + 1, 1, 1);
  return query
  with scoped_visits as (
    select v.id, v.guest_count, date_trunc(p_period, v.visit_date::timestamp) as bucket
    from public.visits v
    join public.partners p on p.id = v.partner_id
    where v.visit_date >= first_day and v.visit_date < last_day
      and (p_partner_id is null or v.partner_id = p_partner_id)
      and (actor_role <> 'partner_admin' or p.status in ('approved', 'suspended'))
  ), visit_counts as (
    select v.bucket, count(*) as visit_count, sum(v.guest_count) as guest_count
    from scoped_visits v group by v.bucket
  ), amounts as (
    select v.bucket,
           sum(coalesce(r.new_amount, c.amount)) filter (where c.status in ('approved', 'paid')) as total,
           sum(c.amount) filter (where c.status = 'paid') as paid_total
    from scoped_visits v
    join public.commission_records c on c.visit_id = v.id
    left join lateral (
      select correction.new_amount from public.commission_corrections correction
      where c.status = 'paid' and correction.commission_id = c.id and correction.status = 'approved'
        and correction.requested_at >= c.paid_at and correction.decided_at is not null
      order by correction.decided_at desc nulls last, correction.id desc limit 1
    ) r on true
    group by v.bucket
  )
  select to_char(v.bucket, case p_period when 'day' then 'YYYY-MM-DD' when 'month' then 'YYYY-MM' else 'YYYY' end),
         v.visit_count, v.guest_count, coalesce(a.total, 0), coalesce(a.paid_total, 0)
  from visit_counts v left join amounts a using (bucket) order by v.bucket;
end;
$function$;

CREATE OR REPLACE FUNCTION bdg_private.request_commission_correction(p_id uuid, p_amount numeric, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  commission public.commission_records%rowtype;
  effective_amount numeric;
  correction_id uuid;
begin
  if auth.uid() is null or public.current_role() is distinct from 'partner_admin' then
    raise exception 'Akses ditolak';
  end if;
  select * into commission from public.commission_records where id = p_id for update;
  if not found or not public.is_partner_admin(commission.partner_id) then
    raise exception 'Akses ditolak';
  end if;
  perform 1 from public.partners where id = commission.partner_id and status = 'approved' for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if commission.status = 'cancelled' then raise exception 'Komisi sudah dibatalkan'; end if;
  effective_amount := commission.amount;
  if commission.status = 'paid' then
    select coalesce((
      select r.new_amount from public.commission_corrections r
      where r.commission_id = p_id and r.status = 'approved'
        and r.requested_at >= commission.paid_at and r.decided_at is not null
      order by r.decided_at desc nulls last, r.id desc limit 1
    ), commission.amount) into effective_amount;
    if exists (select 1 from public.commission_corrections where commission_id = p_id and status = 'pending') then
      raise exception 'Masih ada koreksi yang menunggu keputusan Driver';
    end if;
  end if;
  if p_amount is null or p_amount < 0 or p_amount > 999999999999
     or p_amount <> round(p_amount, 2) or p_amount = effective_amount
     or nullif(btrim(p_reason), '') is null or length(btrim(p_reason)) > 500 then
    raise exception 'Nominal atau alasan koreksi tidak valid';
  end if;
  insert into public.commission_corrections(commission_id, old_amount, new_amount, reason, status, requested_by)
  values (p_id, effective_amount, p_amount, btrim(p_reason),
          case when commission.status = 'paid' then 'pending' else 'approved' end, auth.uid())
  returning id into correction_id;
  if commission.status <> 'paid' then
    update public.commission_records
    set amount = p_amount, status = 'pending', approved_by = null, approved_at = null, updated_at = now()
    where id = p_id;
  end if;
  return correction_id;
end;
$function$;

CREATE OR REPLACE FUNCTION bdg_private.validate_visit_driver_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  driver_role text;
begin
  if exists(select 1 from public.drivers where id=new.driver_id and erased_at is not null)
     or exists(select 1 from public.partners where id=new.partner_id and erased_at is not null) then
    raise exception 'Driver atau Mitra telah dihapus.';
  end if;
  select p.role into driver_role from public.drivers d
  join public.profiles p on p.id = d.user_id
  where d.id = new.driver_id
  for share of p;
  if driver_role = 'partner_admin' then
    raise exception 'Akun tersebut digunakan untuk mengelola Mitra';
  end if;
  return new;
end;
$function$;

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
$function$;
