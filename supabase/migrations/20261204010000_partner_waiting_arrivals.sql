create table bdg_private.partner_arrivals (
  partner_id uuid not null references public.partners(id) on delete cascade,
  id uuid not null,
  plate_no text not null check (plate_no ~ '^[A-Z]{1,3} [0-9]{1,5}( [A-Z]{1,3})?$'),
  reference_code text check (length(reference_code) <= 100),
  guest_count integer not null check (guest_count > 0),
  guest_origin text not null check (length(guest_origin) between 1 and 200),
  arrived_at timestamptz not null default now(),
  status text not null default 'waiting' check (status in ('waiting','cancelled','completed')),
  resolved_at timestamptz,
  visit_id uuid references public.visits(id) on delete set null,
  primary key (partner_id, id)
);
alter table bdg_private.partner_arrivals enable row level security;
revoke all on bdg_private.partner_arrivals from public, anon, authenticated;
create index partner_arrivals_waiting on bdg_private.partner_arrivals (partner_id, arrived_at, id)
  where status = 'waiting';

create function bdg_private.manage_partner_arrival(
  p_partner_id uuid, p_action text, p_id uuid, p_fields jsonb
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  arrival bdg_private.partner_arrivals%rowtype;
  saved_visit uuid;
  final_guest_count integer;
begin
  if auth.uid() is null or public.current_role() is distinct from 'partner_admin'
    or bdg_private.is_partner_operational(p_partner_id) is distinct from true then
    raise exception 'Akses ditolak';
  end if;
  perform 1 from public.partners where id = p_partner_id and status in ('pending','approved') for share;
  if not found then raise exception 'Mitra belum aktif'; end if;

  if p_action = 'list' then
    return coalesce((
      select jsonb_agg(to_jsonb(a) order by a.arrived_at, a.id)
      from bdg_private.partner_arrivals a where a.partner_id = p_partner_id and a.status = 'waiting'
    ), '[]'::jsonb);
  end if;

  if p_id is null then raise exception 'Nomor kedatangan tidak valid'; end if;
  if p_action = 'save' then
    insert into bdg_private.partner_arrivals (partner_id, id, plate_no, reference_code, guest_count, guest_origin)
    values (p_partner_id, p_id, btrim(p_fields->>'plate_no'), nullif(btrim(p_fields->>'reference_code'), ''),
      (p_fields->>'guest_count')::integer, btrim(p_fields->>'guest_origin'))
    on conflict (partner_id, id) do nothing;
  end if;

  select * into arrival from bdg_private.partner_arrivals
  where partner_id = p_partner_id and id = p_id for update;
  if not found then raise exception 'Kedatangan tidak ditemukan'; end if;

  if p_action = 'save' and arrival.status = 'waiting' then
    return to_jsonb(arrival);
  elsif p_action = 'cancel' and arrival.status in ('waiting','cancelled') then
    update bdg_private.partner_arrivals set status = 'cancelled', resolved_at = now()
    where partner_id = p_partner_id and id = p_id and status = 'waiting';
    return jsonb_build_object('status','cancelled');
  elsif p_action = 'complete' and arrival.status = 'completed' then
    return jsonb_build_object('status','completed','visit_id',arrival.visit_id);
  elsif p_action = 'complete' and arrival.status = 'waiting' then
    final_guest_count := (p_fields->>'guest_count')::integer;
    saved_visit := bdg_private.record_partner_visit_with_reference(
      p_partner_id, (p_fields->>'driver_id')::uuid, p_id, final_guest_count, arrival.guest_origin,
      p_fields->>'accommodation', null, null, arrival.reference_code, arrival.plate_no
    );
    update bdg_private.partner_arrivals
    set status = 'completed', resolved_at = now(), visit_id = saved_visit,
        guest_count = final_guest_count
    where partner_id = p_partner_id and id = p_id;
    return jsonb_build_object('status','completed','visit_id',saved_visit);
  end if;
  raise exception 'Kedatangan sudah ditutup atau tindakan tidak valid';
end;
$$;

create function public.manage_partner_arrival(
  p_partner_id uuid, p_action text, p_id uuid default null, p_fields jsonb default '{}'::jsonb
)
returns jsonb language sql set search_path = '' as $$
  select bdg_private.manage_partner_arrival(p_partner_id, p_action, p_id, p_fields);
$$;

revoke all on function bdg_private.manage_partner_arrival(uuid,text,uuid,jsonb) from public, anon, authenticated;
revoke all on function public.manage_partner_arrival(uuid,text,uuid,jsonb) from public, anon, authenticated;
grant execute on function bdg_private.manage_partner_arrival(uuid,text,uuid,jsonb) to authenticated;
grant execute on function public.manage_partner_arrival(uuid,text,uuid,jsonb) to authenticated;
