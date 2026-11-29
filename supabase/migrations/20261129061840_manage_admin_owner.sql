create table bdg_private.admin_owner_management (
  user_id uuid primary key references public.profiles(id),
  address text,
  requested_email text unique,
  requested_by uuid references public.profiles(id),
  revoked_at timestamptz
);
alter table bdg_private.admin_owner_management enable row level security;
revoke all on bdg_private.admin_owner_management from public, anon, authenticated;

create function bdg_private.manage_admin_owner(
  p_owner uuid, p_target uuid, p_action text, p_name text, p_email text, p_phone text, p_address text
) returns void language plpgsql security definer set search_path = '' as $$
declare
  target public.profiles%rowtype;
  account auth.users%rowtype;
  previous_address text;
  pending_email text;
begin
  if not exists(select 1 from public.profiles where id=p_owner and role='owner') then
    raise exception using errcode='42501', message='Hanya Owner yang dapat mengelola Admin Owner.';
  end if;
  if p_target is null or p_target=p_owner or p_action is null or p_action not in ('edit','revoke') then
    raise exception 'Target atau tindakan tidak valid.';
  end if;
  select * into account from auth.users where id=p_target for update;
  if not found then raise exception 'Akun Admin Owner tidak ditemukan.'; end if;
  select * into target from public.profiles where id=p_target for update;
  if p_action='revoke' and target.role='user' and exists (
    select 1 from bdg_private.admin_owner_management where user_id=p_target and revoked_at is not null
  ) then return; end if;
  if not coalesce(target.role='admin_owner' or (target.role='user' and exists (
    select 1 from bdg_private.admin_owner_invites where user_id=p_target and activated_at is null
  )),false) then raise exception 'Akun Admin Owner tidak ditemukan.'; end if;

  if p_action='revoke' then
    insert into bdg_private.admin_owner_management(user_id,revoked_at) values(p_target,now())
    on conflict(user_id) do update set revoked_at=excluded.revoked_at, requested_email=null, requested_by=null;
    delete from bdg_private.admin_owner_invites where user_id=p_target;
    update public.profiles set role='user' where id=p_target;
    insert into public.audit_logs(actor_id,action,target_table,target_id,old_data,new_data)
    values(p_owner,'revoke_admin_owner','profiles',p_target,jsonb_build_object('role',target.role,'email',account.email),
      '{"role":"user","access_revoked":true}');
    return;
  end if;

  p_name := btrim(p_name);
  p_email := lower(btrim(p_email));
  p_phone := public.normalize_whatsapp(p_phone);
  p_address := nullif(btrim(p_address),'');
  if coalesce(length(p_name),0) not between 1 and 150 or p_phone is null
     or p_email is null or length(p_email)>254 or p_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or length(p_address)>300 then raise exception 'Nama, email, WhatsApp, atau alamat tidak valid.'; end if;
  if p_email is distinct from lower(account.email) then
    if exists(select 1 from auth.users where id<>p_target and lower(email)=p_email)
       or exists(select 1 from bdg_private.admin_owner_invites where email=p_email and user_id is distinct from p_target)
       or exists(select 1 from bdg_private.admin_owner_management where requested_email=p_email and user_id<>p_target)
       or exists(select 1 from bdg_private.partner_onboarding where email=p_email) then
      raise exception using errcode='23505', message='Email sudah terdaftar atau sedang digunakan.';
    end if;
    pending_email:=p_email;
  end if;
  select coalesce(m.address,i.address) into previous_address
  from public.profiles p left join bdg_private.admin_owner_management m on m.user_id=p.id
  left join bdg_private.admin_owner_invites i on i.user_id=p.id where p.id=p_target;
  insert into bdg_private.admin_owner_management(user_id,address,requested_email,requested_by)
  values(p_target,p_address,pending_email,p_owner)
  on conflict(user_id) do update set address=excluded.address,
    requested_email=excluded.requested_email,requested_by=excluded.requested_by;
  update public.profiles set full_name=p_name,whatsapp=p_phone where id=p_target;
  update auth.users set raw_user_meta_data=coalesce(raw_user_meta_data,'{}'::jsonb) ||
    jsonb_build_object('full_name',p_name,'whatsapp',p_phone,'address',p_address) where id=p_target;
  update bdg_private.admin_owner_invites set full_name=p_name,whatsapp=p_phone,address=p_address where user_id=p_target;
  insert into public.audit_logs(actor_id,action,target_table,target_id,old_data,new_data)
  values(p_owner,'edit_admin_owner','profiles',p_target,
    jsonb_build_object('name',target.full_name,'whatsapp',target.whatsapp,'address',previous_address,'email',account.email),
    jsonb_build_object('name',p_name,'whatsapp',p_phone,'address',p_address,'requested_email',pending_email));
end;
$$;

create function public.manage_admin_owner(
  p_owner uuid, p_target uuid, p_action text, p_name text, p_email text, p_phone text, p_address text
) returns void language sql security invoker set search_path = '' as $$
  select bdg_private.manage_admin_owner(p_owner,p_target,p_action,p_name,p_email,p_phone,p_address);
$$;
revoke all on function public.manage_admin_owner(uuid,uuid,text,text,text,text,text),
  bdg_private.manage_admin_owner(uuid,uuid,text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.manage_admin_owner(uuid,uuid,text,text,text,text,text),
  bdg_private.manage_admin_owner(uuid,uuid,text,text,text,text,text) to service_role;

create function bdg_private.sync_admin_owner_email()
returns trigger language plpgsql security definer set search_path = '' as $$
declare request_owner uuid;
begin
  if old.email is not distinct from new.email or exists(
    select 1 from bdg_private.admin_owner_management where user_id=new.id and revoked_at is not null
  ) then return new; end if;
  if not exists(select 1 from public.profiles where id=new.id and role='admin_owner')
     and not exists(select 1 from bdg_private.admin_owner_invites where user_id=new.id) then return new; end if;
  select requested_by into request_owner from bdg_private.admin_owner_management
    where user_id=new.id and requested_email=lower(new.email) for update;
  if not found or new.email_confirmed_at is null then
    raise exception 'Perubahan email harus sesuai permintaan Owner yang masih berlaku.';
  end if;
  update public.profiles set email=new.email where id=new.id;
  update bdg_private.admin_owner_invites set email=lower(new.email) where user_id=new.id;
  update bdg_private.admin_owner_management set requested_email=null,requested_by=null where user_id=new.id;
  insert into public.audit_logs(actor_id,action,target_table,target_id,old_data,new_data)
  values(request_owner,'verify_admin_owner_email','profiles',new.id,
    jsonb_build_object('email',old.email),jsonb_build_object('email',new.email));
  return new;
end;
$$;
revoke all on function bdg_private.sync_admin_owner_email() from public,anon,authenticated;
create trigger bdg_sync_admin_owner_email after update of email on auth.users
for each row execute function bdg_private.sync_admin_owner_email();

create function bdg_private.my_admin_owner_email_request()
returns text language sql stable security definer set search_path = '' as $$
  select m.requested_email from bdg_private.admin_owner_management m
  join public.profiles p on p.id=m.user_id and p.role='admin_owner'
  where m.user_id=(select auth.uid()) and m.revoked_at is null;
$$;
create function public.my_admin_owner_email_request()
returns text language sql stable security invoker set search_path = '' as $$
  select bdg_private.my_admin_owner_email_request();
$$;
revoke all on function public.my_admin_owner_email_request(), bdg_private.my_admin_owner_email_request() from public,anon;
grant execute on function public.my_admin_owner_email_request(), bdg_private.my_admin_owner_email_request() to authenticated;

create or replace function bdg_private.list_admin_owner_accounts()
returns table(id uuid,full_name text,email text,whatsapp text,status text,source text,appointed_at timestamptz,address text)
language sql stable security definer set search_path = '' as $$
  select p.id,p.full_name,u.email::text,p.whatsapp,
    case when p.role='admin_owner' and u.email_confirmed_at is not null then 'Aktif' else 'Menunggu Aktivasi' end,
    case when i.user_id is not null then 'Pendaftaran Langsung oleh Owner' else 'Sumber belum tercatat' end,
    i.created_at,case when m.user_id is not null then m.address else i.address end
  from public.profiles p join auth.users u on u.id=p.id
  left join bdg_private.admin_owner_invites i on i.user_id=p.id
  left join bdg_private.admin_owner_management m on m.user_id=p.id
  where (p.role='admin_owner' or (p.role='user' and i.user_id is not null))
    and m.revoked_at is null and (select public.current_role())='owner';
$$;
