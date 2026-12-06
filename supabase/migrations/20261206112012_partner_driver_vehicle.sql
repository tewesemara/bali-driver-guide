create function bdg_private.partner_update_driver_vehicle(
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

create function public.partner_update_driver_vehicle(
  p_partner_id uuid, p_driver_id uuid, p_expected jsonb, p_changes jsonb
) returns jsonb language sql security invoker set search_path = '' as $$
  select bdg_private.partner_update_driver_vehicle(p_partner_id, p_driver_id, p_expected, p_changes);
$$;

revoke all on function public.partner_update_driver_vehicle(uuid,uuid,jsonb,jsonb),
  bdg_private.partner_update_driver_vehicle(uuid,uuid,jsonb,jsonb) from public, anon, authenticated;
grant execute on function public.partner_update_driver_vehicle(uuid,uuid,jsonb,jsonb),
  bdg_private.partner_update_driver_vehicle(uuid,uuid,jsonb,jsonb) to authenticated;
