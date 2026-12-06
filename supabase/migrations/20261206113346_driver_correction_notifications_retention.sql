create table public.driver_correction_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient uuid,
  kind text not null check (kind in ('submitted','approved','rejected','profile_updated')),
  created_at timestamptz not null default now()
);
alter table public.driver_correction_notifications enable row level security;
revoke all on public.driver_correction_notifications from public, anon, authenticated;
grant select on public.driver_correction_notifications to authenticated;
create policy "Read own correction notices" on public.driver_correction_notifications
  for select to authenticated using (
    recipient = (select auth.uid()) or (
      recipient is null and (select public.current_role()) in ('owner','admin_owner')
    )
  );
create index driver_correction_notifications_recipient_created_idx
  on public.driver_correction_notifications (recipient, created_at desc);

create function bdg_private.notify_driver_profile_correction()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.driver_correction_notifications(kind) values ('submitted');
  elsif old.status = 'pending' and new.status in ('approved','rejected') then
    insert into public.driver_correction_notifications(recipient,kind) values (new.submitted_by,new.status);
    if new.status = 'approved' then
      insert into public.driver_correction_notifications(recipient,kind)
      select user_id,'profile_updated' from public.drivers where id = new.driver_id and user_id is not null;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.notify_driver_profile_correction() from public, anon, authenticated;
create trigger notify_driver_profile_correction
  after insert or update of status on public.driver_profile_corrections
  for each row execute function bdg_private.notify_driver_profile_correction();

-- Stop serving evidence at expiration even if the scheduled deletion is delayed.
drop policy "BDG staff read submitted evidence" on storage.objects;
create policy "BDG staff read submitted evidence" on storage.objects
  for select to authenticated using (
    bucket_id = 'bdg-driver-identity'
    and (select public.current_role()) in ('owner','admin_owner')
    and exists (
      select 1 from public.driver_profile_corrections r where r.document_path = name
      and (r.decided_at is null or r.decided_at > now() - interval '30 days')
    )
  );

-- Storage API removes the object bytes and metadata. Never delete storage.objects directly.
create function public.list_driver_identity_cleanup()
returns table (object_path text) language sql security invoker set search_path = '' as $$
  select candidates.object_path from (
    select r.document_path as object_path, r.decided_at as due
    from public.driver_profile_corrections r
    where r.document_path is not null and r.decided_at <= now() - interval '30 days'
    union all
    select o.name, o.created_at from storage.objects o
    where o.bucket_id = 'bdg-driver-identity' and o.created_at <= now() - interval '48 hours'
      and not exists (select 1 from public.driver_profile_corrections r where r.document_path = o.name)
  ) candidates order by candidates.due, candidates.object_path limit 100;
$$;
create function public.finish_driver_identity_cleanup(p_paths text[])
returns void language sql security invoker set search_path = '' as $$
  update public.driver_profile_corrections r set document_path = null
  where r.document_path = any(p_paths) and r.decided_at <= now() - interval '30 days'
  and not exists (
    select 1 from storage.objects o where o.bucket_id = 'bdg-driver-identity' and o.name = r.document_path
  );
$$;

revoke all on function public.list_driver_identity_cleanup(), public.finish_driver_identity_cleanup(text[])
  from public, anon, authenticated;
grant execute on function public.list_driver_identity_cleanup(), public.finish_driver_identity_cleanup(text[])
  to service_role;
grant select, update(document_path) on public.driver_profile_corrections to service_role;
