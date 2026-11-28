create function bdg_private.change_driver_status(
  p_driver_id uuid, p_expected_status text, p_new_status text, p_reason text default null
)
returns text language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  action_name text;
  reason text := nullif(btrim(p_reason), '');
begin
  if actor is null or public.current_role() is distinct from 'owner' then
    raise exception 'Hanya Owner yang dapat mengubah status Driver';
  end if;
  action_name := case
    when p_expected_status='Menunggu' and p_new_status='Aktif' then 'activate_driver'
    when p_expected_status='Aktif' and p_new_status='Tidak Aktif' then 'deactivate_driver'
    when p_expected_status='Tidak Aktif' and p_new_status='Aktif' then 'reactivate_driver'
  end;
  if action_name is null then raise exception 'Perubahan status tidak diizinkan'; end if;
  if action_name='deactivate_driver' and reason is null then
    raise exception 'Alasan penonaktifan wajib diisi';
  end if;
  if length(reason)>500 then raise exception 'Alasan maksimal 500 karakter'; end if;

  update public.drivers set status=p_new_status
  where id=p_driver_id and status=p_expected_status;
  if not found then raise exception 'Status Driver sudah berubah atau data tidak ditemukan. Muat ulang daftar.'; end if;
  insert into public.audit_logs(actor_id,action,target_table,target_id,old_data,new_data)
  values(actor,action_name,'drivers',p_driver_id,
    jsonb_build_object('status',p_expected_status),
    jsonb_build_object('status',p_new_status,'reason',reason));
  return p_new_status;
end;
$$;

create function bdg_private.guard_driver_status()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare
  status_function_owner name;
begin
  select pg_get_userbyid(proowner) into status_function_owner
  from pg_proc where oid='bdg_private.change_driver_status(uuid,text,text,text)'::regprocedure;
  if current_user is distinct from status_function_owner then
    raise exception 'Gunakan fungsi perubahan status Driver';
  end if;
  return new;
end;
$$;

create trigger guard_driver_status
after update on public.drivers
for each row when (old.status is distinct from new.status)
execute function bdg_private.guard_driver_status();

create function public.change_driver_status(
  p_driver_id uuid, p_expected_status text, p_new_status text, p_reason text default null
)
returns text language sql security invoker set search_path = '' as $$
  select bdg_private.change_driver_status(p_driver_id,p_expected_status,p_new_status,p_reason);
$$;

revoke all on function bdg_private.guard_driver_status() from public,anon,authenticated;
revoke all on function public.change_driver_status(uuid,text,text,text),
  bdg_private.change_driver_status(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.change_driver_status(uuid,text,text,text),
  bdg_private.change_driver_status(uuid,text,text,text) to authenticated;
