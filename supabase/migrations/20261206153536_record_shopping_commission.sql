alter table public.visits add column shopper_count integer;
alter table public.visits add constraint visits_shopper_count_in_guest_range
  check (shopper_count between 0 and guest_count);

create function bdg_private.set_visit_shopping_commission(
  p_visit_id uuid, p_shopper_count integer, p_amount numeric, p_receipts jsonb, p_paid boolean
) returns void language plpgsql security definer set search_path = '' as $$
declare
  visit public.visits%rowtype;
begin
  if auth.uid() is null or public.current_role() is distinct from 'partner_admin' then
    raise exception 'Akses ditolak';
  end if;
  select * into visit from public.visits v where v.id = p_visit_id
    and bdg_private.is_partner_operational(v.partner_id) for update;
  if not found then raise exception 'Kunjungan tidak tersedia'; end if;
  if p_shopper_count is null or p_shopper_count not between 0 and visit.guest_count then
    raise exception 'Jumlah tamu belanja harus antara 0 dan jumlah tamu pada kunjungan';
  end if;
  if p_paid is null or (p_amount is null) = (p_receipts is null) then
    raise exception 'Pilih satu sumber nominal komisi';
  end if;

  if p_receipts is not null then
    if jsonb_typeof(p_receipts) <> 'array' then raise exception 'Rincian nota tidak valid'; end if;
    if exists (
      select 1 from jsonb_array_elements(p_receipts) as item
      where item ? 'reference' and (
        jsonb_typeof(item->'reference') <> 'string' or length(btrim(item->>'reference')) > 100
      )
    ) then raise exception 'Nomor nota tidak valid'; end if;
    perform bdg_private.set_visit_commission_receipts(p_visit_id, p_receipts, p_paid);
  else
    if p_amount <> trunc(p_amount) then raise exception 'Masukkan nominal rupiah bulat'; end if;
    perform public.set_visit_commission_payment(p_visit_id, p_amount, false, p_paid);
  end if;
  update public.visits set shopper_count = p_shopper_count where id = p_visit_id;
end;
$$;

create function public.set_visit_shopping_commission(
  p_visit_id uuid, p_shopper_count integer, p_amount numeric, p_receipts jsonb, p_paid boolean
) returns void language sql security invoker set search_path = '' as $$
  select bdg_private.set_visit_shopping_commission(p_visit_id,p_shopper_count,p_amount,p_receipts,p_paid);
$$;

revoke all on function bdg_private.set_visit_shopping_commission(uuid,integer,numeric,jsonb,boolean),
  public.set_visit_shopping_commission(uuid,integer,numeric,jsonb,boolean) from public, anon, authenticated;
grant execute on function bdg_private.set_visit_shopping_commission(uuid,integer,numeric,jsonb,boolean),
  public.set_visit_shopping_commission(uuid,integer,numeric,jsonb,boolean) to authenticated;
