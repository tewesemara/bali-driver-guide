begin;

create table public.commission_receipts (
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null references public.commission_records(id) on delete cascade,
  visit_id uuid not null references public.visits(id) on delete cascade,
  partner_id uuid not null references public.partners(id) on delete restrict,
  visit_date date not null,
  guest_name text not null check (length(btrim(guest_name)) between 1 and 150),
  receipt_code text not null check (length(btrim(receipt_code)) between 1 and 100),
  receipt_key text generated always as (lower(btrim(receipt_code))) stored,
  purchase_amount numeric(14,2),
  commission_percent numeric(5,2),
  commission_amount numeric(14,2) not null check (commission_amount between 0 and 999999999999),
  created_at timestamptz not null default now(),
  check (
    (purchase_amount is null and commission_percent is null)
    or (
      purchase_amount between 0 and 999999999999
      and commission_percent between 0 and 100
      and commission_amount = round(purchase_amount * commission_percent / 100, 2)
    )
  )
);

create unique index commission_receipts_partner_receipt_key_uq
  on public.commission_receipts(partner_id, visit_date, receipt_key);

alter table public.commission_receipts enable row level security;
revoke all on public.commission_receipts from public, anon, authenticated;

create function bdg_private.set_visit_commission_receipts(
  p_visit_id uuid, p_receipts jsonb, p_paid boolean
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  visit public.visits%rowtype;
  commission_id uuid;
  total_amount numeric;
begin
  if actor is null or public.current_role() is distinct from 'partner_admin' then
    raise exception 'Akses ditolak';
  end if;
  if p_paid is null then raise exception 'Status pembayaran tidak valid'; end if;
  if p_receipts is null or jsonb_typeof(p_receipts) is distinct from 'array' then
    raise exception 'Tambahkan setidaknya satu nota';
  end if;
  if jsonb_array_length(p_receipts) < 1 then
    raise exception 'Tambahkan setidaknya satu nota';
  end if;
  if exists (select 1 from jsonb_array_elements(p_receipts) as item(value)
             where jsonb_typeof(item.value) is distinct from 'object') then
    raise exception 'Data nota tidak valid';
  end if;

  select * into visit from public.visits
  where id = p_visit_id and bdg_private.is_partner_operational(partner_id)
  for update;
  if not found then raise exception 'Kunjungan tidak tersedia atau akses ditolak'; end if;
  perform 1 from public.partners where id=visit.partner_id and status in ('pending','approved') for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if visit.no_commission_at is not null
     or exists (select 1 from public.commission_records where visit_id=p_visit_id) then
    raise exception 'Komisi sudah ditentukan';
  end if;

  if exists (
    select 1 from jsonb_to_recordset(p_receipts) as r(
      guest_name text, receipt_code text, purchase_amount numeric,
      commission_percent numeric, manual_amount numeric
    )
    where nullif(btrim(r.guest_name),'') is null or length(btrim(r.guest_name)) > 150
       or nullif(btrim(r.receipt_code),'') is null or length(btrim(r.receipt_code)) > 100
       or (r.purchase_amount is null and (
            r.commission_percent is not null or r.manual_amount is null
            or r.manual_amount < 0 or r.manual_amount > 999999999999
            or r.manual_amount <> round(r.manual_amount,2)
          ))
       or (r.purchase_amount is not null and (
            r.purchase_amount < 0 or r.purchase_amount > 999999999999
            or r.purchase_amount <> round(r.purchase_amount,2)
            or r.commission_percent is null or r.commission_percent < 0
            or r.commission_percent > 100 or r.commission_percent <> round(r.commission_percent,2)
            or r.manual_amount is not null
          ))
  ) then
    raise exception 'Lengkapi nama tamu, nomor nota, dan data komisi dengan benar';
  end if;

  if exists (
    select 1 from jsonb_to_recordset(p_receipts) as r(receipt_code text)
    group by lower(btrim(r.receipt_code)) having count(*) > 1
  ) then raise exception 'Nomor nota tidak boleh sama dalam satu pengajuan'; end if;

  if exists (
    select 1 from jsonb_to_recordset(p_receipts) as r(receipt_code text)
    join public.commission_receipts saved
      on saved.partner_id=visit.partner_id and saved.visit_date=visit.visit_date
      and saved.receipt_key=lower(btrim(r.receipt_code))
  ) then raise exception 'Nomor nota sudah pernah dicatat untuk Mitra ini'; end if;

  select coalesce(sum(case when r.purchase_amount is null then r.manual_amount
                           else round(r.purchase_amount*r.commission_percent/100,2) end),0)
    into total_amount
  from jsonb_to_recordset(p_receipts) as r(
    purchase_amount numeric, commission_percent numeric, manual_amount numeric
  );
  if total_amount < 0 or total_amount > 999999999999 or total_amount <> round(total_amount,2) then
    raise exception 'Total komisi tidak valid';
  end if;

  insert into public.commission_records(visit_id,partner_id,driver_id,amount)
  values(visit.id,visit.partner_id,visit.driver_id,total_amount)
  returning id into commission_id;

  insert into public.commission_receipts(
    commission_id,visit_id,partner_id,visit_date,guest_name,receipt_code,
    purchase_amount,commission_percent,commission_amount
  )
  select commission_id,visit.id,visit.partner_id,visit.visit_date,btrim(r.guest_name),btrim(r.receipt_code),
    r.purchase_amount,r.commission_percent,
    case when r.purchase_amount is null then r.manual_amount
         else round(r.purchase_amount*r.commission_percent/100,2) end
  from jsonb_to_recordset(p_receipts) as r(
    guest_name text, receipt_code text, purchase_amount numeric,
    commission_percent numeric, manual_amount numeric
  );

  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,old_data,new_data)
  values(actor,visit.partner_id,'set_visit_commission_receipts','visits',visit.id,
    '{"status":"undetermined"}',
    jsonb_build_object('status','pending','amount',total_amount,'receipt_count',jsonb_array_length(p_receipts)));

  if p_paid then
    perform public.approve_commission(commission_id);
    perform public.pay_commission(commission_id,null);
  end if;
exception
  when unique_violation then
    raise exception 'Nomor nota sudah pernah dicatat untuk Mitra ini';
end;
$$;

create function public.set_visit_commission_receipts(p_visit_id uuid,p_receipts jsonb,p_paid boolean)
returns void language sql security invoker set search_path = '' as $$
  select bdg_private.set_visit_commission_receipts(p_visit_id,p_receipts,p_paid);
$$;
revoke all on function public.set_visit_commission_receipts(uuid,jsonb,boolean),
  bdg_private.set_visit_commission_receipts(uuid,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.set_visit_commission_receipts(uuid,jsonb,boolean),
  bdg_private.set_visit_commission_receipts(uuid,jsonb,boolean) to authenticated;

create or replace function bdg_private.list_commission_management()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id,
    'visit_id', case when access.full_details then c.visit_id end,
    'visit_date', case when access.full_details then v.visit_date end,
    'reference_code', case when access.full_details then v.reference_code end,
    'driver', d.name,
    'phone', case when public.current_role() = 'partner_admin' then d.phone else null end,
    'linked', d.user_id is not null,
    'partner', p.name,
    'amount', c.amount,
    'status', c.status,
    'paid_at', c.paid_at,
    'purchase_receipts', case when public.current_role() in ('owner','admin_owner','partner_admin')
      then coalesce((select jsonb_agg(jsonb_build_object(
        'guest_name',r.guest_name,'receipt_code',r.receipt_code,
        'purchase_amount',r.purchase_amount,'commission_percent',r.commission_percent,
        'commission_amount',r.commission_amount
      ) order by r.created_at,r.id) from public.commission_receipts r where r.commission_id=c.id),'[]'::jsonb)
      else '[]'::jsonb end,
    'corrections', coalesce((select jsonb_agg(to_jsonb(r) order by r.requested_at,r.id)
      from public.commission_corrections r where r.commission_id=c.id
        and ((select public.current_role()) <> 'driver' or r.status='pending'
             or (select bdg_private.subscription_history_allowed()))),'[]'::jsonb)
  ) order by c.created_at desc,c.id),'[]'::jsonb)
  from public.commission_records c
  join public.visits v on v.id=c.visit_id
  join public.drivers d on d.id=c.driver_id
  join public.partners p on p.id=c.partner_id
  cross join (select public.current_role()<>'driver' or bdg_private.subscription_history_allowed() as full_details) access
  where (select auth.uid()) is not null and (
    (select public.current_role()) in ('owner','admin_owner')
    or ((select public.current_role())='driver' and d.user_id=(select auth.uid())
        and ((select bdg_private.subscription_history_allowed()) or exists(
          select 1 from public.commission_corrections r where r.commission_id=c.id and r.status='pending')))
    or ((select public.current_role())='partner_admin'
        and p.status in ('pending','approved') and bdg_private.is_partner_operational(c.partner_id))
  );
$$;

commit;
