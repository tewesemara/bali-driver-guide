-- Run from the protected directory containing the original before/after CSV.
-- The transaction stops if a row is missing or has been edited since backfill.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create temporary table bdg_format_restore (
  relation regclass, key_column name, row_key text, before_values jsonb, after_values jsonb
) on commit drop;
\copy pg_temp.bdg_format_restore from 'bdg-format-before-after.csv' with (format csv, header true)

do $restore$
declare
  target regclass;
  patch record;
  assignments text;
  restored integer;
  matches boolean;
  allowed constant regclass[] := array[
    'public.drivers', 'public.profiles', 'public.partners', 'public.visits',
    'public.guides', 'public.bookings', 'bdg_private.admin_owner_invites',
    'bdg_private.admin_owner_management'
  ]::regclass[];
begin
  if exists (select from pg_temp.bdg_format_restore where relation <> all(allowed)) then
    raise exception 'Snapshot memuat tabel di luar cakupan.';
  end if;
  for target in select distinct relation from pg_temp.bdg_format_restore order by relation loop
    execute format('alter table %s disable trigger bdg_format_identity', target);
  end loop;
  for patch in select * from pg_temp.bdg_format_restore order by relation, row_key loop
    select string_agg(format('%1$I = values_before.%1$I', key), ', ')
      into assignments from jsonb_object_keys(patch.before_values) as key;
    execute format(
      'update %1$s as dest set %2$s
       from jsonb_populate_record(null::%1$s, $1) as values_before
       where dest.%3$I::text = $2 and to_jsonb(dest) @> $3
         and to_jsonb(dest)->>''erased_at'' is null',
      patch.relation, assignments, patch.key_column
    ) using patch.before_values, patch.row_key, patch.after_values;
    get diagnostics restored = row_count;
    if restored <> 1 then
      raise exception 'Baris berubah, dihapus, atau tidak ditemukan; rollback dibatalkan.';
    end if;
    execute format('select to_jsonb(dest) @> $1 from %s as dest where dest.%I::text = $2',
      patch.relation, patch.key_column)
      into matches using patch.before_values, patch.row_key;
    if matches is distinct from true then
      raise exception 'Trigger lain mencegah pemulihan persis; rollback dibatalkan.';
    end if;
  end loop;
  for target in select distinct relation from pg_temp.bdg_format_restore order by relation loop
    execute format('alter table %s enable trigger bdg_format_identity', target);
  end loop;
end;
$restore$;

commit;
