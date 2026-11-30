-- Preview by default. Apply with psql -v bdg_apply=on from a protected,
-- empty working directory after verifying a recoverable database backup.
\set ON_ERROR_STOP on
\if :{?bdg_apply}
\else
\set bdg_apply off
\endif

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';
\if :bdg_apply
lock table public.drivers, public.profiles, public.partners, public.visits,
  public.guides, public.bookings, bdg_private.admin_owner_invites,
  bdg_private.admin_owner_management in share row exclusive mode;
\endif

create temporary table bdg_format_preview (
  relation regclass, key_column name, row_key text, before_values jsonb, after_values jsonb
) on commit drop;

do $preview$
declare
  spec record;
begin
  for spec in
    select * from (values
      ('public.drivers', 'id', '{"name":"title","phone":"phone","address":"title","vehicle_type":"title","plate_no":"upper","kabupaten":"title","asal_tamu":"title","tamu_menginap_di":"title"}'),
      ('public.profiles', 'id', '{"full_name":"title","email":"lower","whatsapp":"phone"}'),
      ('public.partners', 'id', '{"name":"title","address":"title","kabupaten":"title","contact_name":"title","phone":"phone","email":"lower"}'),
      ('public.visits', 'id', '{"guest_origin":"title","accommodation":"title"}'),
      ('public.guides', 'id', '{"name":"title","address":"title"}'),
      ('public.bookings', 'id', '{"guest_name":"title","hotel":"title","destination":"title"}'),
      ('bdg_private.admin_owner_invites', 'email', '{"full_name":"title","whatsapp":"phone","address":"title"}'),
      ('bdg_private.admin_owner_management', 'user_id', '{"address":"title"}')
    ) as mapping(relation_name, key_column, fields)
  loop
    execute format($sql$
      insert into pg_temp.bdg_format_preview
      select %L::regclass, %L, source.%I::text, patch.old, patch.new
      from %s as source
      cross join lateral (
        select jsonb_object_agg(field, to_jsonb(source)->field) as old,
               jsonb_object_agg(field, formatted) as new
        from jsonb_each_text($1) as f(field, kind)
        cross join lateral (
          select bdg_private.format_identity(to_jsonb(source)->>field, kind) as formatted
        ) as x
        where formatted is distinct from to_jsonb(source)->>field
      ) as patch
      where to_jsonb(source)->>'erased_at' is null and patch.new is not null
    $sql$, spec.relation_name, spec.key_column, spec.key_column, spec.relation_name)
    using spec.fields::jsonb;
  end loop;
end;
$preview$;

select relation, count(*) as rows_to_update
from pg_temp.bdg_format_preview group by relation order by relation::text;

create temporary table bdg_format_collisions on commit drop as
with contacts(relation, field, value) as (
  select 'drivers', 'phone', bdg_private.format_identity(phone, 'phone') from public.drivers
  union all select 'partners', 'phone', bdg_private.format_identity(phone, 'phone') from public.partners where erased_at is null
  union all select 'partners', 'email', bdg_private.format_identity(email, 'lower') from public.partners where erased_at is null
  union all select 'profiles', 'whatsapp', bdg_private.format_identity(whatsapp, 'phone') from public.profiles
  union all select 'profiles', 'email', bdg_private.format_identity(email, 'lower') from public.profiles
), collisions as (
  select relation, field, count(*) as affected_rows
  from contacts
  where case when field = 'email' then nullif(value, '') is not null
    else value ~ '^628[1-9][0-9]{7,10}$' end
  group by relation, field, value
  having count(*) > 1
)
select relation, field, count(*) as duplicate_groups, sum(affected_rows) as affected_rows
from collisions group by relation, field;

table pg_temp.bdg_format_collisions;

\if :bdg_apply
do $validate$
begin
  if exists (select from pg_temp.bdg_format_collisions) then
    raise exception 'Konflik email atau WhatsApp; tidak ada perubahan yang disimpan.';
  end if;
end;
$validate$;

-- This snapshot contains personal data. Keep it outside the repository.
\copy pg_temp.bdg_format_preview to 'bdg-format-before-after.csv' with (format csv, header true)

do $apply$
declare
  patch record;
  assignments text;
  changed integer;
  matches boolean;
begin
  for patch in select * from pg_temp.bdg_format_preview order by relation, row_key loop
    select string_agg(format('%1$I = values_after.%1$I', key), ', ')
      into assignments from jsonb_object_keys(patch.after_values) as key;
    execute format(
      'update %1$s as dest set %2$s
       from jsonb_populate_record(null::%1$s, $1) as values_after
       where dest.%3$I::text = $2 and to_jsonb(dest) @> $3',
      patch.relation, assignments, patch.key_column
    ) using patch.after_values, patch.row_key, patch.before_values;
    get diagnostics changed = row_count;
    if changed <> 1 then raise exception 'Baris berubah atau tidak ditemukan; transaksi dibatalkan.'; end if;
    execute format('select to_jsonb(dest) @> $1 from %s as dest where dest.%I::text = $2',
      patch.relation, patch.key_column)
      into matches using patch.after_values, patch.row_key;
    if matches is distinct from true then
      raise exception 'Hasil trigger berbeda dari preview; transaksi dibatalkan.';
    end if;
  end loop;
end;
$apply$;
commit;
\else
rollback;
\endif
