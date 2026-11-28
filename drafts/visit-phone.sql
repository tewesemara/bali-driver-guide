CREATE OR REPLACE FUNCTION bdg_private.partner_visit_rows_with_phone(p_partner_id uuid)
 RETURNS TABLE(id uuid, visit_date date, created_at timestamp with time zone, driver_name text, driver_phone text, guest_count integer, guest_origin text, accommodation text, notes text, commission_status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select v.id,v.visit_date,v.created_at,d.name,d.phone,v.guest_count,v.guest_origin,v.accommodation,v.notes,
    coalesce(c.status,case when v.no_commission_at is null then 'undetermined' else 'no_commission' end)
  from public.visits v
  join public.partners p on p.id=v.partner_id
  join public.drivers d on d.id=v.driver_id
  left join public.commission_records c on c.visit_id=v.id
  where v.partner_id=p_partner_id and p.status='approved'
    and (select auth.uid()) is not null and (select public.current_role())='partner_admin'
    and (select public.is_partner_admin(p_partner_id));
$function$
;
CREATE OR REPLACE FUNCTION public.partner_visit_rows_with_phone(p_partner_id uuid)
 RETURNS TABLE(id uuid, visit_date date, created_at timestamp with time zone, driver_name text, driver_phone text, guest_count integer, guest_origin text, accommodation text, notes text, commission_status text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select * from bdg_private.partner_visit_rows_with_phone(p_partner_id);
$function$
;
revoke all on function public.partner_visit_rows_with_phone(uuid), bdg_private.partner_visit_rows_with_phone(uuid) from public, anon, authenticated;
grant execute on function public.partner_visit_rows_with_phone(uuid), bdg_private.partner_visit_rows_with_phone(uuid) to authenticated;
