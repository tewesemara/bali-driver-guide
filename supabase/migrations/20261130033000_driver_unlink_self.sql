create function bdg_private.unlink_own_driver_account()
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  driver_id uuid;
begin
  if actor is null or not exists (
    select 1 from public.profiles where id = actor and role = 'driver'
  ) then
    raise exception using errcode = '42501', message = 'Hanya Driver yang dapat memutus tautan akunnya.';
  end if;

  update public.drivers
  set user_id = null
  where user_id = actor and erased_at is null
  returning id into driver_id;

  if driver_id is not null then
    insert into public.audit_logs(actor_id, action, target_table, target_id)
    values (actor, 'unlink_own_driver_account', 'drivers', driver_id);
  end if;

  return true;
end;
$$;

create function public.unlink_own_driver_account()
returns boolean language sql security invoker set search_path = '' as $$
  select bdg_private.unlink_own_driver_account();
$$;

revoke all on function public.unlink_own_driver_account(), bdg_private.unlink_own_driver_account()
  from public, anon, authenticated;
grant execute on function public.unlink_own_driver_account(), bdg_private.unlink_own_driver_account()
  to authenticated;
