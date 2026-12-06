create table bdg_private.commission_receipts (
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null references public.commission_records(id) on delete cascade,
  correction_id uuid references public.commission_corrections(id) on delete cascade,
  receipts jsonb not null
);

alter table bdg_private.commission_receipts enable row level security;
revoke all on bdg_private.commission_receipts from public, anon, authenticated;
create unique index commission_receipts_initial on bdg_private.commission_receipts (commission_id) where correction_id is null;
create unique index commission_receipts_correction on bdg_private.commission_receipts (correction_id) where correction_id is not null;

create function bdg_private.commission_receipt_total(p_receipts jsonb)
returns numeric
language plpgsql immutable
set search_path = ''
as $$
declare
  receipt jsonb;
  spend numeric;
  rate numeric;
  total numeric := 0;
begin
  if jsonb_typeof(p_receipts) is distinct from 'array' then
    raise exception 'Rincian nota tidak valid';
  end if;
  if jsonb_array_length(p_receipts) not between 1 and 100 then
    raise exception 'Masukkan 1–100 nota belanja';
  end if;
  for receipt in select value from jsonb_array_elements(p_receipts) loop
    if jsonb_typeof(receipt->'spend') is distinct from 'number'
       or jsonb_typeof(receipt->'rate') is distinct from 'number' then
      raise exception 'Lengkapi jumlah belanja dan persentase pada setiap nota';
    end if;
    spend := (receipt->>'spend')::numeric;
    rate := (receipt->>'rate')::numeric;
    if spend not between 0 and 999999999999 or spend <> trunc(spend)
       or rate not between 0 and 100 or rate <> round(rate, 2) then
      raise exception 'Jumlah belanja atau persentase komisi tidak valid';
    end if;
    total := total + round(spend * rate / 100);
  end loop;
  if total > 999999999999 then raise exception 'Total komisi terlalu besar'; end if;
  return total;
end;
$$;

create function bdg_private.set_visit_commission_receipts(p_visit_id uuid, p_receipts jsonb, p_paid boolean)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_commission_id uuid;
begin
  perform public.set_visit_commission_payment(
    p_visit_id, bdg_private.commission_receipt_total(p_receipts), false, p_paid);
  select c.id into strict v_commission_id from public.commission_records c where c.visit_id = p_visit_id;
  insert into bdg_private.commission_receipts(commission_id, receipts)
  values (v_commission_id, p_receipts);
end;
$$;

create function bdg_private.request_commission_receipt_correction(p_id uuid, p_receipts jsonb, p_reason text)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_correction_id uuid;
begin
  v_correction_id := bdg_private.request_commission_correction(
    p_id, bdg_private.commission_receipt_total(p_receipts), p_reason);
  insert into bdg_private.commission_receipts(commission_id, correction_id, receipts)
  values (p_id, v_correction_id, p_receipts);
end;
$$;

create function bdg_private.read_commission_receipts(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  commission public.commission_records%rowtype;
  v_correction_id uuid;
  result jsonb;
begin
  select * into commission from public.commission_records where id = p_id;
  if not found or auth.uid() is null then raise exception 'Akses ditolak'; end if;
  if coalesce(public.current_role(), '') not in ('owner', 'admin_owner')
     and not (public.current_role() is not distinct from 'partner_admin'
              and bdg_private.is_partner_operational(commission.partner_id)) then
    raise exception 'Akses ditolak';
  end if;

  select c.id into v_correction_id
  from public.commission_corrections c
  where c.commission_id = p_id and c.status = 'approved'
    and (commission.paid_at is null or c.requested_at < commission.paid_at or c.decided_at is not null)
  order by (commission.paid_at is not null and c.requested_at >= commission.paid_at) desc,
           case when commission.paid_at is not null and c.requested_at >= commission.paid_at
                then c.decided_at else c.requested_at end desc nulls last,
           c.id desc
  limit 1;

  select r.receipts into result from bdg_private.commission_receipts r
  where r.commission_id = p_id and r.correction_id is not distinct from v_correction_id;
  return coalesce(result, '[]'::jsonb);
end;
$$;

create function public.set_visit_commission_receipts(p_visit_id uuid, p_receipts jsonb, p_paid boolean)
returns void language sql set search_path = ''
as $$ select bdg_private.set_visit_commission_receipts(p_visit_id, p_receipts, p_paid); $$;

create function public.request_commission_receipt_correction(p_id uuid, p_receipts jsonb, p_reason text)
returns void language sql set search_path = ''
as $$ select bdg_private.request_commission_receipt_correction(p_id, p_receipts, p_reason); $$;

create function public.read_commission_receipts(p_id uuid)
returns jsonb language sql stable set search_path = ''
as $$ select bdg_private.read_commission_receipts(p_id); $$;

revoke all on function bdg_private.commission_receipt_total(jsonb) from public, anon, authenticated;
revoke all on function bdg_private.set_visit_commission_receipts(uuid,jsonb,boolean),
  bdg_private.request_commission_receipt_correction(uuid,jsonb,text), bdg_private.read_commission_receipts(uuid),
  public.set_visit_commission_receipts(uuid,jsonb,boolean),
  public.request_commission_receipt_correction(uuid,jsonb,text), public.read_commission_receipts(uuid)
  from public, anon, authenticated;
grant execute on function bdg_private.set_visit_commission_receipts(uuid,jsonb,boolean),
  bdg_private.request_commission_receipt_correction(uuid,jsonb,text), bdg_private.read_commission_receipts(uuid),
  public.set_visit_commission_receipts(uuid,jsonb,boolean),
  public.request_commission_receipt_correction(uuid,jsonb,text), public.read_commission_receipts(uuid)
  to authenticated;
