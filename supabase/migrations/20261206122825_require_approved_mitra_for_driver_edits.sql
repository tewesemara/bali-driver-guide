-- The production intake helper also permits pending Mitra for arrivals.
create or replace function bdg_private.partner_update_driver_vehicle(
  p_partner_id uuid, p_driver_id uuid, p_expected jsonb, p_changes jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid;
  driver public.drivers%rowtype;
  previous jsonb;
  updated jsonb;
  vehicle text;
  plate text;
begin
  actor := bdg_private.check_driver_intake(p_partner_id, 'partner_update_driver_vehicle', 60);
  if not exists (select 1 from public.partners where id = p_partner_id and status = 'approved') then
    raise exception 'Mitra belum disetujui';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'object'
    or jsonb_typeof(p_expected) is distinct from 'object' then
    raise exception 'Data kendaraan tidak valid';
  end if;
  if p_changes = '{}'::jsonb or p_changes - array['vehicle_type','plate_no'] <> '{}'::jsonb
    or exists (
      select 1 from jsonb_each(p_changes) entry
      where jsonb_typeof(entry.value) <> 'string' or not (p_expected ? entry.key)
    ) then
    raise exception 'Data kendaraan tidak valid';
  end if;

  select d.* into driver from public.drivers d
  where d.id = p_driver_id and d.status in ('Aktif','Tidak Aktif')
    and not exists (select 1 from public.profiles p where p.id = d.user_id and p.role = 'partner_admin')
  for update;
  if not found then raise exception 'Driver tidak tersedia'; end if;

  previous := jsonb_build_object('vehicle_type', driver.vehicle_type, 'plate_no', driver.plate_no);
  vehicle := driver.vehicle_type;
  plate := driver.plate_no;
  if p_changes ? 'vehicle_type' then
    if previous->'vehicle_type' is distinct from p_expected->'vehicle_type' then
      raise exception 'Jenis kendaraan sudah berubah. Muat ulang profil Driver.';
    end if;
    vehicle := bdg_private.format_identity(p_changes->>'vehicle_type', 'title');
    if length(vehicle) not between 1 and 100 then raise exception 'Jenis kendaraan tidak valid'; end if;
  end if;
  if p_changes ? 'plate_no' then
    if previous->'plate_no' is distinct from p_expected->'plate_no' then
      raise exception 'Plat nomor sudah berubah. Muat ulang profil Driver.';
    end if;
    plate := upper(regexp_replace(p_changes->>'plate_no', '[[:space:]]+', '', 'g'));
    if plate !~ '^[A-Z]{1,3}[0-9]{1,5}[A-Z]{0,3}$' then
      raise exception 'Masukkan plat seperti DK 1998 JJ';
    end if;
    plate := btrim(regexp_replace(plate, '^([A-Z]+)([0-9]+)([A-Z]*)$', '\1 \2 \3'));
  end if;

  updated := jsonb_build_object('vehicle_type', vehicle, 'plate_no', plate);
  if updated <> previous then
    update public.drivers set vehicle_type = vehicle, plate_no = plate where id = driver.id
    returning jsonb_build_object('vehicle_type', vehicle_type, 'plate_no', plate_no) into updated;
    insert into public.audit_logs(actor_id, partner_id, action, target_table, target_id, old_data, new_data)
    values (actor, p_partner_id, 'partner_update_driver_vehicle', 'drivers', driver.id, previous, updated);
  end if;
  return updated;
end;
$$;

create or replace function bdg_private.partner_submit_profile_correction(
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
  if not exists (select 1 from public.partners where id = p_partner_id and status = 'approved') then
    raise exception 'Mitra belum disetujui';
  end if;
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
