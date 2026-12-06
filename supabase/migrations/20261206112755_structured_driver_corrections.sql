create table public.driver_profile_corrections (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null,
  partner_id uuid not null,
  submitted_by uuid not null,
  old_values jsonb not null,
  new_values jsonb not null,
  reason text,
  document_type text check (document_type in ('SIM', 'KTP')),
  document_path text unique,
  driver_consent boolean not null default false,
  submitted_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  decided_at timestamptz,
  decided_by uuid,
  rejection_reason text
);

alter table public.driver_profile_corrections enable row level security;
revoke all on public.driver_profile_corrections from public, anon, authenticated;
grant select on public.driver_profile_corrections to authenticated;

create policy "BDG staff review profile corrections" on public.driver_profile_corrections
  for select to authenticated using ((select public.current_role()) in ('owner', 'admin_owner'));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bdg-driver-identity', 'bdg-driver-identity', false, 5242880, array['image/jpeg', 'image/png']);

create policy "Approved Mitra upload own identity evidence" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'bdg-driver-identity'
    and (select public.current_role()) = 'partner_admin'
    and split_part(name, '/', 1) = (select auth.uid())::text
    and name ~ '^[a-f0-9-]{36}/[a-f0-9-]{36}\.(jpg|png)$'
    and exists (
      select 1 from public.partners p where p.status = 'approved' and public.is_partner_admin(p.id)
    )
  );

create policy "BDG staff read submitted evidence" on storage.objects
  for select to authenticated using (
    bucket_id = 'bdg-driver-identity'
    and (select public.current_role()) in ('owner', 'admin_owner')
    and exists (select 1 from public.driver_profile_corrections r where r.document_path = name)
  );

create function bdg_private.partner_submit_profile_correction(
  p_partner_id uuid, p_driver_id uuid, p_changes jsonb, p_reason text,
  p_document_type text, p_document_path text, p_consent boolean
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid;
  driver public.drivers%rowtype;
  previous jsonb := '{}'::jsonb;
  proposed jsonb := '{}'::jsonb;
  entry record;
  corrected text;
  request_id uuid;
begin
  actor := bdg_private.check_driver_intake(p_partner_id, 'partner_submit_profile_correction', 10);
  if jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'Data koreksi tidak valid';
  end if;
  if p_changes = '{}'::jsonb or p_changes - array['name','kabupaten','address','license_no'] <> '{}'::jsonb
    or length(btrim(p_reason)) > 500 then
    raise exception 'Data koreksi tidak valid';
  end if;
  select d.* into driver from public.drivers d where d.id = p_driver_id
    and d.status in ('Aktif','Tidak Aktif')
    and not exists (select 1 from public.profiles p where p.id = d.user_id and p.role = 'partner_admin')
    for share;
  if not found then raise exception 'Driver tidak tersedia'; end if;

  for entry in select * from jsonb_each(p_changes) loop
    if jsonb_typeof(entry.value) <> 'string' then raise exception 'Data koreksi tidak valid'; end if;
    corrected := btrim(entry.value #>> '{}');
    if corrected = '' or length(corrected) > (case entry.key
      when 'name' then 150 when 'address' then 300 when 'license_no' then 50 else 100 end) then
      raise exception 'Data koreksi tidak valid';
    end if;
    if entry.key = 'kabupaten' and corrected not in
      ('Badung','Bangli','Buleleng','Gianyar','Jembrana','Karangasem','Klungkung','Tabanan','Denpasar') then
      raise exception 'Kabupaten tidak valid';
    end if;
    if corrected is distinct from (to_jsonb(driver)->>entry.key) then
      previous := previous || jsonb_build_object(entry.key, to_jsonb(driver)->entry.key);
      proposed := proposed || jsonb_build_object(entry.key, corrected);
    end if;
  end loop;
  if proposed = '{}'::jsonb then raise exception 'Belum ada perubahan data'; end if;

  if proposed ?| array['name','license_no'] then
    if p_consent is distinct from true or p_document_type is null or p_document_type not in ('SIM','KTP')
      or p_document_path is null or split_part(p_document_path, '/', 1) <> actor::text
      or not exists (
        select 1 from storage.objects o where o.bucket_id = 'bdg-driver-identity'
        and o.name = p_document_path and o.owner_id = actor::text
        and o.created_at > now() - interval '24 hours'
        and o.metadata->>'mimetype' in ('image/jpeg','image/png')
        and (o.metadata->>'size')::numeric between 1 and 5242880
      ) then
      raise exception 'Bukti identitas dan persetujuan Driver wajib tersedia';
    end if;
  elsif p_document_path is not null or p_document_type is not null then
    raise exception 'Bukti identitas hanya diperlukan untuk nama atau No. SIM/KTP';
  end if;

  insert into public.driver_profile_corrections
    (driver_id, partner_id, submitted_by, old_values, new_values, reason, document_type, document_path, driver_consent)
  values (driver.id, p_partner_id, actor, previous, proposed, nullif(btrim(p_reason), ''),
    p_document_type, p_document_path, coalesce(p_consent, false))
  returning id into request_id;
  insert into public.audit_logs(actor_id, partner_id, action, target_table, target_id, new_data)
  values(actor, p_partner_id, 'partner_submit_profile_correction', 'drivers', driver.id,
    jsonb_build_object('request_id', request_id));
  return request_id;
end;
$$;

create function public.partner_submit_profile_correction(
  p_partner_id uuid, p_driver_id uuid, p_changes jsonb, p_reason text,
  p_document_type text, p_document_path text, p_consent boolean
) returns uuid language sql security invoker set search_path = '' as $$
  select bdg_private.partner_submit_profile_correction(
    p_partner_id, p_driver_id, p_changes, p_reason, p_document_type, p_document_path, p_consent
  );
$$;

revoke all on function public.partner_submit_profile_correction(uuid,uuid,jsonb,text,text,text,boolean),
  bdg_private.partner_submit_profile_correction(uuid,uuid,jsonb,text,text,text,boolean)
  from public, anon, authenticated;
grant execute on function public.partner_submit_profile_correction(uuid,uuid,jsonb,text,text,text,boolean),
  bdg_private.partner_submit_profile_correction(uuid,uuid,jsonb,text,text,text,boolean)
  to authenticated;
