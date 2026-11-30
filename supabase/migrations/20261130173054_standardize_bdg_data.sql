-- Format explicit identity fields on writes, without changing policies or historical rows.
create function bdg_private.format_identity(value text, kind text)
returns text language plpgsql immutable strict security invoker
set search_path = pg_catalog as $function$
declare
  clean text := btrim(regexp_replace(value collate pg_catalog."und-x-icu",
    '[[:space:]' || chr(65279) || ']+', ' ', 'g'));
  phone text;
  word text;
  part text;
  candidate text;
  first_upper text;
  result text[] := array[]::text[];
  exceptions constant jsonb := '{
    "pt":"PT","cv":"CV","bdg":"BDG","byd":"BYD","rt":"RT","rw":"RW","bmw":"BMW","sim":"SIM","ktp":"KTP","suv":"SUV",
    "x5":"X5","iphone":"iPhone","ipad":"iPad","mcdonald''s":"McDonald''s"
  }';
begin
  case kind
    when 'upper' then return upper(clean collate pg_catalog."und-x-icu");
    when 'lower' then return lower(clean collate pg_catalog."und-x-icu");
    when 'phone' then
      phone := replace(replace(clean, ' ', ''), '-', '');
      if phone ~ '^(0|[+]?62)8[1-9][0-9]{7,10}$' then
        return public.normalize_whatsapp(phone);
      end if;
      return clean;
    when 'title' then
      foreach word in array string_to_array(lower(clean collate pg_catalog."und-x-icu"), ' ') loop
        candidate := exceptions ->> replace(word, '’', chr(39));
        if candidate is not null and strpos(word, '’') > 0 then
          candidate := replace(candidate, chr(39), '’');
        end if;
        if candidate is null then
          candidate := '';
          for part in select captures[1] from regexp_matches(word collate pg_catalog."und-x-icu",
              '([^[:punct:]]+|[[:punct:]]+)', 'g') as captures loop
            first_upper := upper(left(part, 1) collate pg_catalog."und-x-icu");
            candidate := candidate || coalesce(exceptions ->> part,
              left(first_upper, 1) || lower(substr(first_upper, 2) collate pg_catalog."und-x-icu") || substr(part, 2));
          end loop;
        end if;
        result := array_append(result, candidate);
      end loop;
      return regexp_replace(array_to_string(result, ' '), '\mUc Silver\M', 'UC SILVER', 'g');
    else raise exception 'Format identitas BDG tidak dikenal: %', kind;
  end case;
end;
$function$;

-- Existing auth and RPC triggers can write as privileged roles. This formatter
-- only transforms NEW and uses the caller's permissions for its pure helper.
create function bdg_private.format_identity_on_write()
returns trigger language plpgsql security invoker set search_path = pg_catalog as $function$
declare
  incoming jsonb := to_jsonb(new);
  previous jsonb;
  fields jsonb := tg_argv[0]::jsonb;
  entry record;
  patch jsonb := '{}'::jsonb;
begin
  if incoming->>'erased_at' is not null then return new; end if;
  if tg_op = 'UPDATE' then previous := to_jsonb(old); end if;
  for entry in select key, value from jsonb_each_text(fields) loop
    if incoming->entry.key is distinct from previous->entry.key then
      patch := patch || jsonb_build_object(
        entry.key, bdg_private.format_identity(incoming->>entry.key, entry.value)
      );
    end if;
  end loop;
  return jsonb_populate_record(new, patch);
end;
$function$;

revoke all on function bdg_private.format_identity_on_write() from public, anon, authenticated, service_role;

create trigger bdg_format_identity before insert or update of
  name, phone, address, vehicle_type, plate_no, kabupaten, asal_tamu, tamu_menginap_di
on public.drivers for each row execute function bdg_private.format_identity_on_write(
  '{"name":"title","phone":"phone","address":"title","vehicle_type":"title","plate_no":"upper","kabupaten":"title","asal_tamu":"title","tamu_menginap_di":"title"}'
);
create trigger bdg_format_identity before insert or update of full_name, email, whatsapp
on public.profiles for each row execute function bdg_private.format_identity_on_write(
  '{"full_name":"title","email":"lower","whatsapp":"phone"}'
);
create trigger bdg_format_identity before insert or update of name, address, kabupaten, contact_name, phone, email
on public.partners for each row execute function bdg_private.format_identity_on_write(
  '{"name":"title","address":"title","kabupaten":"title","contact_name":"title","phone":"phone","email":"lower"}'
);
create trigger bdg_format_identity before insert or update of guest_origin, accommodation
on public.visits for each row execute function bdg_private.format_identity_on_write(
  '{"guest_origin":"title","accommodation":"title"}'
);
create trigger bdg_format_identity before insert or update of name, address
on public.guides for each row execute function bdg_private.format_identity_on_write(
  '{"name":"title","address":"title"}'
);
create trigger bdg_format_identity before insert or update of guest_name, hotel, destination
on public.bookings for each row execute function bdg_private.format_identity_on_write(
  '{"guest_name":"title","hotel":"title","destination":"title"}'
);
create trigger bdg_format_identity before insert or update of full_name, whatsapp, address
on bdg_private.admin_owner_invites for each row execute function bdg_private.format_identity_on_write(
  '{"full_name":"title","whatsapp":"phone","address":"title"}'
);
create trigger bdg_format_identity before insert or update of address
on bdg_private.admin_owner_management for each row execute function bdg_private.format_identity_on_write(
  '{"address":"title"}'
);
