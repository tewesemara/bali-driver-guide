create index driver_profile_corrections_status_submitted_idx
  on public.driver_profile_corrections (status, submitted_at desc, id);

create function bdg_private.decide_driver_profile_correction(
  p_id uuid, p_approve boolean, p_reason text
) returns text language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  proposal public.driver_profile_corrections%rowtype;
  driver public.drivers%rowtype;
  rejection text := nullif(btrim(p_reason), '');
  outcome text;
begin
  if actor is null or not coalesce(public.current_role() in ('owner','admin_owner'), false) then
    raise exception 'Akses ditolak';
  end if;
  if p_approve is null or (not p_approve and (rejection is null or length(rejection) > 500)) then
    raise exception 'Isi alasan penolakan dengan maksimal 500 karakter';
  end if;

  select * into proposal from public.driver_profile_corrections where id = p_id for update;
  if not found or proposal.status <> 'pending' then
    raise exception 'Usulan sudah diproses atau tidak ditemukan. Muat ulang daftar.';
  end if;

  if p_approve then
    select * into driver from public.drivers where id = proposal.driver_id for update;
    if not found or driver.status not in ('Aktif','Tidak Aktif') then
      raise exception 'Driver tidak tersedia';
    end if;
    if exists (
      select 1 from jsonb_each(proposal.old_values) f
      where to_jsonb(driver)->f.key is distinct from f.value
    ) then
      raise exception 'Data Driver sudah berubah. Tolak usulan ini dan minta pengajuan baru.';
    end if;
    if proposal.new_values ?| array['name','license_no'] and not exists (
      select 1 from storage.objects o where o.bucket_id = 'bdg-driver-identity'
        and o.name = proposal.document_path
    ) then
      raise exception 'Bukti identitas tidak tersedia';
    end if;
    update public.drivers set
      name = coalesce(proposal.new_values->>'name', name),
      kabupaten = coalesce(proposal.new_values->>'kabupaten', kabupaten),
      address = coalesce(proposal.new_values->>'address', address),
      license_no = coalesce(proposal.new_values->>'license_no', license_no)
    where id = driver.id;
  end if;

  outcome := case when p_approve then 'approved' else 'rejected' end;
  update public.driver_profile_corrections
  set status = outcome, decided_at = now(), decided_by = actor,
      rejection_reason = case when p_approve then null else rejection end
  where id = p_id;

  insert into public.audit_logs(actor_id, partner_id, action, target_table, target_id, new_data)
  values(actor, proposal.partner_id, 'decide_driver_profile_correction', 'drivers', proposal.driver_id,
    jsonb_build_object('request_id', p_id, 'status', outcome));
  return outcome;
end;
$$;

create function public.decide_driver_profile_correction(p_id uuid, p_approve boolean, p_reason text)
returns text language sql security invoker set search_path = '' as $$
  select bdg_private.decide_driver_profile_correction(p_id, p_approve, p_reason);
$$;

revoke all on function public.decide_driver_profile_correction(uuid,boolean,text),
  bdg_private.decide_driver_profile_correction(uuid,boolean,text) from public, anon, authenticated;
grant execute on function public.decide_driver_profile_correction(uuid,boolean,text),
  bdg_private.decide_driver_profile_correction(uuid,boolean,text) to authenticated;

create view public.driver_profile_correction_review with (security_invoker = true) as
select r.*, d.name as driver_name, p.name as partner_name
from public.driver_profile_corrections r
left join public.drivers d on d.id = r.driver_id
left join public.partners p on p.id = r.partner_id;

revoke all on public.driver_profile_correction_review from public, anon, authenticated;
grant select on public.driver_profile_correction_review to authenticated;
