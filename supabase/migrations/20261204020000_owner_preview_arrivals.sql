create function bdg_private.owner_preview_arrivals(p_partner_id uuid)
returns table(plate_no text, reference_code text, guest_count integer, arrived_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select a.plate_no, a.reference_code, a.guest_count, a.arrived_at
  from bdg_private.partner_arrivals a
  join public.partners p on p.id = a.partner_id
  where auth.uid() is not null and public.current_role() = 'owner'
    and a.partner_id = p_partner_id and a.status = 'waiting'
    and p.status in ('pending', 'approved')
  order by a.arrived_at, a.id;
$$;

create function public.owner_preview_arrivals(p_partner_id uuid)
returns table(plate_no text, reference_code text, guest_count integer, arrived_at timestamptz)
language sql stable set search_path = '' as $$
  select * from bdg_private.owner_preview_arrivals(p_partner_id);
$$;

revoke all on function bdg_private.owner_preview_arrivals(uuid) from public, anon, authenticated;
revoke all on function public.owner_preview_arrivals(uuid) from public, anon, authenticated;
grant execute on function bdg_private.owner_preview_arrivals(uuid) to authenticated;
grant execute on function public.owner_preview_arrivals(uuid) to authenticated;
