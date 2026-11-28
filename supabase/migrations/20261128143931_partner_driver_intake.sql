CREATE OR REPLACE FUNCTION bdg_private.search_drivers(p_partner_id uuid, p_keyword text)
 RETURNS TABLE(driver_id uuid, name text, phone text, kabupaten text, vehicle_type text, plate_no text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id uuid;
    v_keyword text;
    v_phone text;
    v_result_count integer;
BEGIN

    v_user_id := (SELECT auth.uid());
    v_keyword := btrim(regexp_replace(COALESCE(p_keyword, ''), '[[:space:]]+', ' ', 'g'));

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Silakan login terlebih dahulu';
    END IF;

    IF public.current_role()
        IS DISTINCT FROM 'partner_admin' THEN
        RAISE EXCEPTION 'Akses pencarian tidak diizinkan';
    END IF;

    IF NOT public.is_partner_admin(p_partner_id) THEN
        RAISE EXCEPTION 'Anda bukan Admin Mitra ini';
    END IF;

    PERFORM 1
    FROM public.partners p
    WHERE p.id = p_partner_id
      AND p.status = 'approved'
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mitra belum aktif';
    END IF;

    IF char_length(v_keyword) < 3
       OR char_length(v_keyword) > 100 THEN
        RAISE EXCEPTION
            'Kata kunci harus antara 3 dan 100 karakter';
    END IF;

    v_phone := regexp_replace(
        regexp_replace(v_keyword, '[^0-9]', '', 'g'),
        '^0', '62'
    );

    RETURN QUERY
    SELECT
        d.id,
        d.name,
        d.phone,
        d.kabupaten,
        d.vehicle_type,
        d.plate_no,
        d.status
    FROM public.drivers d
    WHERE d.status IN ('Aktif', 'Tidak Aktif')
      AND NOT EXISTS (
          SELECT 1 FROM public.profiles p
          WHERE p.id = d.user_id AND p.role = 'partner_admin'
      )
      AND (
          strpos(lower(btrim(regexp_replace(d.name, '[[:space:]]+', ' ', 'g'))), lower(v_keyword)) > 0
          OR (
              char_length(v_phone) >= 3
              AND strpos(
                  regexp_replace(
                      regexp_replace(
                          d.phone, '[^0-9]', '', 'g'
                      ),
                      '^0', '62'
                  ),
                  v_phone
              ) > 0
          )
      )
    ORDER BY d.name, d.id
    LIMIT 20;

    GET DIAGNOSTICS v_result_count = ROW_COUNT;

    INSERT INTO public.audit_logs (
        actor_id,
        partner_id,
        action,
        target_table,
        new_data
    )
    VALUES (
        v_user_id,
        p_partner_id,
        'search_drivers',
        'drivers',
        jsonb_build_object(
            'search_type',
            CASE
                WHEN char_length(v_phone) >= 3
                THEN 'name_or_phone'
                ELSE 'name'
            END,
            'result_count', v_result_count
        )
    );

END;
$function$;

-- Keep provenance and correction suggestions in the existing staff-readable audit log.
create index audit_logs_driver_intake_lookup
on public.audit_logs (partner_id, created_at)
where action in ('partner_add_driver','partner_suggest_driver_correction');

create function bdg_private.check_driver_intake(p_partner_id uuid,p_action text,p_limit integer)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null or public.current_role() is distinct from 'partner_admin'
     or not public.is_partner_admin(p_partner_id) then raise exception 'Akses ditolak'; end if;
  -- Serialize intake per Mitra before counting; the shared phone index handles cross-Mitra races.
  perform pg_advisory_xact_lock(hashtextextended('driver-intake:' || p_partner_id::text,0));
  perform 1 from public.partners where id=p_partner_id and status='approved' for share;
  if not found then raise exception 'Mitra belum aktif'; end if;
  if (select count(*) from public.audit_logs where partner_id=p_partner_id and action=p_action
      and created_at >= now()-interval '1 hour') >= p_limit then
    raise exception 'Batas pengiriman per jam tercapai. Coba lagi nanti.';
  end if;
  return actor;
end;
$$;

create function bdg_private.partner_add_driver(
  p_partner_id uuid,p_name text,p_phone text,p_kabupaten text,p_address text,
  p_vehicle_type text,p_plate_no text,p_license_no text,p_consent boolean
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid;
  phone_number text;
  driver uuid;
begin
  actor := bdg_private.check_driver_intake(p_partner_id,'partner_add_driver',20);
  if p_consent is distinct from true then raise exception 'Persetujuan Driver wajib dikonfirmasi'; end if;
  phone_number := public.normalize_whatsapp(p_phone);
  if phone_number is null or nullif(btrim(p_name),'') is null or length(btrim(p_name))>150
     or length(p_address)>300 or length(p_vehicle_type)>100 or length(p_plate_no)>30 or length(p_license_no)>50
     or (nullif(p_kabupaten,'') is not null and p_kabupaten not in
       ('Badung','Bangli','Buleleng','Gianyar','Jembrana','Karangasem','Klungkung','Tabanan','Denpasar')) then
    raise exception 'Data Driver tidak valid';
  end if;
  insert into public.drivers(name,phone,kabupaten,address,vehicle_type,plate_no,license_no,status)
  values(btrim(p_name),phone_number,nullif(p_kabupaten,''),nullif(btrim(p_address),''),
         nullif(btrim(p_vehicle_type),''),nullif(btrim(p_plate_no),''),nullif(btrim(p_license_no),''),'Aktif')
  on conflict ((regexp_replace(regexp_replace(phone,'[^0-9]','','g'),'^0','62'))) do nothing
  returning id into driver;
  if driver is null then
    raise exception 'Nomor WhatsApp sudah terdaftar. Cari dan gunakan data Driver yang sudah tersedia.';
  end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
  values(actor,p_partner_id,'partner_add_driver','drivers',driver,jsonb_build_object('consent_attested',true));
  return driver;
end;
$$;

create function bdg_private.partner_suggest_driver_correction(p_partner_id uuid,p_driver_id uuid,p_notes text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid;
begin
  actor := bdg_private.check_driver_intake(p_partner_id,'partner_suggest_driver_correction',10);
  if nullif(btrim(p_notes),'') is null or length(btrim(p_notes))>500 then
    raise exception 'Isi usulan koreksi dengan maksimal 500 karakter';
  end if;
  if not exists(select 1 from public.drivers d where d.id=p_driver_id
    and d.status in ('Aktif','Tidak Aktif')
    and not exists(select 1 from public.profiles p where p.id=d.user_id and p.role='partner_admin')) then
    raise exception 'Driver tidak tersedia';
  end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
  values(actor,p_partner_id,'partner_suggest_driver_correction','drivers',p_driver_id,jsonb_build_object('notes',btrim(p_notes)));
end;
$$;

create function public.partner_add_driver(
  p_partner_id uuid,p_name text,p_phone text,p_kabupaten text,p_address text,
  p_vehicle_type text,p_plate_no text,p_license_no text,p_consent boolean
) returns uuid language sql security invoker set search_path = '' as $$
  select bdg_private.partner_add_driver(p_partner_id,p_name,p_phone,p_kabupaten,p_address,
                                         p_vehicle_type,p_plate_no,p_license_no,p_consent);
$$;
create function public.partner_suggest_driver_correction(p_partner_id uuid,p_driver_id uuid,p_notes text)
returns void language sql security invoker set search_path = '' as $$
  select bdg_private.partner_suggest_driver_correction(p_partner_id,p_driver_id,p_notes);
$$;
revoke all on function bdg_private.check_driver_intake(uuid,text,integer) from public,anon,authenticated;
revoke all on function
  public.partner_add_driver(uuid,text,text,text,text,text,text,text,boolean),
  bdg_private.partner_add_driver(uuid,text,text,text,text,text,text,text,boolean),
  public.partner_suggest_driver_correction(uuid,uuid,text),bdg_private.partner_suggest_driver_correction(uuid,uuid,text)
  from public,anon,authenticated;
grant execute on function
  public.partner_add_driver(uuid,text,text,text,text,text,text,text,boolean),
  bdg_private.partner_add_driver(uuid,text,text,text,text,text,text,text,boolean),
  public.partner_suggest_driver_correction(uuid,uuid,text),bdg_private.partner_suggest_driver_correction(uuid,uuid,text)
  to authenticated;
