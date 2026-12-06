CREATE OR REPLACE FUNCTION bdg_private.record_partner_visit_with_reference(p_partner_id uuid, p_driver_id uuid, p_request_id uuid, p_guest_count integer, p_guest_origin text, p_accommodation text, p_notes text, p_amount numeric, p_reference_code text, p_arrival_plate_no text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid := auth.uid();
  saved_id uuid;
begin
  if actor is null or public.current_role() is distinct from 'partner_admin'
    or not bdg_private.is_partner_operational(p_partner_id) then
    raise exception 'Akses ditolak';
  end if;
  perform 1 from public.partners where id=p_partner_id and status in ('pending','approved') for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if p_request_id is null or p_guest_count is null or p_guest_count < 1
     or nullif(btrim(p_guest_origin), '') is null or length(btrim(p_guest_origin)) > 200
     or length(btrim(p_accommodation)) > 200
     or p_arrival_plate_no is null or p_arrival_plate_no !~ '^[A-Z]{1,3} [0-9]{1,5}( [A-Z]{1,3})?$'
     or length(p_notes) > 500 or length(btrim(p_reference_code)) > 100 then
    raise exception 'Data kunjungan tidak valid';
  end if;
  if p_amount is not null and
     (p_amount < 0 or p_amount > 999999999999 or p_amount <> round(p_amount, 2)) then
    raise exception 'Nominal komisi tidak valid';
  end if;
  insert into public.visits(partner_id, driver_id, recorded_by, visit_date, guest_count,
                            guest_origin, accommodation, notes, request_id, reference_code, arrival_plate_no)
  values(p_partner_id,p_driver_id,actor,(now() at time zone 'Asia/Makassar')::date,p_guest_count,
         btrim(p_guest_origin),nullif(btrim(p_accommodation),''),nullif(btrim(p_notes),''),p_request_id,nullif(btrim(p_reference_code),''),p_arrival_plate_no)
  on conflict (partner_id, request_id) do nothing returning id into saved_id;
  if saved_id is null then
    select id into saved_id from public.visits where partner_id=p_partner_id
      and request_id=p_request_id and recorded_by=actor;
    if not found then raise exception 'Permintaan kunjungan tidak tersedia'; end if;
    return saved_id;
  end if;
  if p_amount is not null then
    insert into public.commission_records(visit_id,partner_id,driver_id,amount,notes)
    values(saved_id,p_partner_id,p_driver_id,p_amount,nullif(btrim(p_notes),''));
  end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
  values(actor,p_partner_id,'record_partner_visit','visits',saved_id,
         jsonb_build_object('driver_id',p_driver_id,'guest_count',p_guest_count,'amount',p_amount));
  return saved_id;
exception when unique_violation then
  if exists(select 1 from public.visits where partner_id=p_partner_id and visit_date=(now() at time zone 'Asia/Makassar')::date and lower(reference_code)=lower(btrim(p_reference_code))) then raise exception 'Kode Referensi sudah digunakan hari ini. Gunakan kode berbeda.'; end if;
  raise;
end;
$function$;
