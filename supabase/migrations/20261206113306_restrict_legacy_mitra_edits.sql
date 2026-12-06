-- Preserve the Driver self-service implementation and deny access through the old Mitra endpoints.
alter function bdg_private.edit_driver_profile(uuid,uuid,text,text,text,text,text)
  rename to edit_own_driver_profile_impl;
revoke all on function bdg_private.edit_own_driver_profile_impl(uuid,uuid,text,text,text,text,text)
  from public, anon, authenticated;

create function bdg_private.edit_driver_profile(
  p_partner_id uuid, p_driver_id uuid, p_name text, p_address text,
  p_kabupaten text, p_vehicle_type text, p_plate_no text
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.current_role() is distinct from 'driver' then
    raise exception 'Mitra harus menggunakan Usulkan Koreksi Profil atau Edit Kendaraan';
  end if;
  perform bdg_private.edit_own_driver_profile_impl(
    p_partner_id, p_driver_id, p_name, p_address, p_kabupaten, p_vehicle_type, p_plate_no
  );
end;
$$;

revoke all on function bdg_private.edit_driver_profile(uuid,uuid,text,text,text,text,text)
  from public, anon, authenticated;
grant execute on function bdg_private.edit_driver_profile(uuid,uuid,text,text,text,text,text) to authenticated;

create or replace function public.edit_driver_profile(
  p_partner_id uuid, p_driver_id uuid, p_name text, p_address text,
  p_kabupaten text, p_vehicle_type text, p_plate_no text
) returns void language sql security invoker set search_path = '' as $$
  select bdg_private.edit_driver_profile(p_partner_id,p_driver_id,p_name,p_address,p_kabupaten,p_vehicle_type,p_plate_no);
$$;

revoke all on function
  public.edit_driver_profile_phone(uuid,uuid,text,text,text,text,text,text),
  bdg_private.edit_driver_profile_phone(uuid,uuid,text,text,text,text,text,text),
  public.mitra_correct_driver_identity(uuid,uuid,text,text,text,text,boolean),
  bdg_private.mitra_correct_driver_identity(uuid,uuid,text,text,text,text,boolean),
  public.partner_suggest_driver_correction(uuid,uuid,text),
  bdg_private.partner_suggest_driver_correction(uuid,uuid,text)
  from public, anon, authenticated;
