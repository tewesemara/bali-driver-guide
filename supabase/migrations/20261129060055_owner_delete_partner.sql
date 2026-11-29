create function bdg_private.owner_delete_partner(p_partner_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  deleted_partner public.partners%rowtype;
begin
  if not exists (select 1 from public.profiles where id=actor and role='owner') then
    raise exception using errcode='42501', message='Hanya Owner yang dapat menghapus Mitra.';
  end if;

  select * into deleted_partner from public.partners where id=p_partner_id for update;
  if not found then raise exception 'Mitra tidak ditemukan.'; end if;
  if exists (select 1 from public.visits where partner_id=p_partner_id)
     or exists (select 1 from public.commission_records where partner_id=p_partner_id)
     or exists (select 1 from public.driver_phone_requests where partner_id=p_partner_id) then
    raise exception 'Mitra memiliki riwayat operasional. Gunakan Nonaktifkan untuk menghentikan akses.';
  end if;

  delete from public.partners where id=p_partner_id;
  insert into public.audit_logs(actor_id,action,target_table,target_id,old_data)
  values(actor,'delete_partner','partners',p_partner_id,
    jsonb_build_object('name',deleted_partner.name,'status',deleted_partner.status));
end;
$$;

create function public.owner_delete_partner(p_partner_id uuid)
returns void language sql security invoker set search_path = '' as $$
  select bdg_private.owner_delete_partner(p_partner_id);
$$;

revoke all on function public.owner_delete_partner(uuid), bdg_private.owner_delete_partner(uuid)
  from public, anon, authenticated;
grant execute on function public.owner_delete_partner(uuid), bdg_private.owner_delete_partner(uuid)
  to authenticated;

-- Force application users through the audited path.
drop policy "owner delete partners" on public.partners;
revoke delete on public.partners from public, anon, authenticated;
