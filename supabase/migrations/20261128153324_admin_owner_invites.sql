create table bdg_private.admin_owner_invites (
  email text primary key,
  user_id uuid unique references auth.users(id) on delete cascade deferrable initially deferred,
  owner_id uuid not null,
  full_name text not null,
  whatsapp text not null,
  address text,
  attempt_id uuid not null,
  last_attempt_at timestamptz not null default now(),
  delivery_status text not null default 'sending',
  activated_at timestamptz,
  created_at timestamptz not null default now()
);
alter table bdg_private.admin_owner_invites enable row level security;
revoke all on bdg_private.admin_owner_invites from public,anon,authenticated;

-- Edge reserves the address before asking Auth to send an invitation.
create function bdg_private.prepare_admin_owner_invite(
  p_owner uuid,p_email text,p_name text,p_whatsapp text,p_address text,p_resend boolean
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  email_address text := lower(btrim(p_email));
  invite bdg_private.admin_owner_invites%rowtype;
  attempt uuid := gen_random_uuid();
  confirmed boolean := false;
begin
  if not exists(select 1 from public.profiles where id=p_owner and role='owner') then
    raise exception 'Hanya Owner yang dapat mengundang Admin Owner';
  end if;
  if email_address is null or length(email_address)>254 or email_address !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or p_resend is null then raise exception 'Email tidak valid'; end if;
  perform pg_advisory_xact_lock(hashtextextended('admin-owner-invite:'||email_address,0));
  select * into invite from bdg_private.admin_owner_invites where email=email_address for update;
  if found and invite.last_attempt_at > now()-interval '60 seconds' then
    raise exception 'Tunggu satu menit sebelum mengirim ulang undangan';
  end if;
  if p_resend then
    if invite.user_id is null or invite.activated_at is not null then raise exception 'Undangan tidak tersedia'; end if;
    select u.email_confirmed_at is not null into confirmed
    from auth.users u join public.profiles p on p.id=u.id
    where u.id=invite.user_id and lower(u.email)=email_address and p.role='user';
    if not found then raise exception 'Undangan tidak tersedia'; end if;
    update bdg_private.admin_owner_invites set owner_id=p_owner,attempt_id=attempt,last_attempt_at=now(),delivery_status='sending'
    where email=email_address returning * into invite;
  else
    if invite.user_id is not null or exists(select 1 from auth.users where lower(email)=email_address) then
      raise exception 'Email sudah terdaftar. Periksa email kembali.';
    end if;
    if nullif(btrim(p_name),'') is null or length(btrim(p_name))>150
       or nullif(btrim(p_whatsapp),'') is null or length(p_address)>300 then raise exception 'Data undangan tidak valid'; end if;
    insert into bdg_private.admin_owner_invites(email,owner_id,full_name,whatsapp,address,attempt_id)
    values(email_address,p_owner,btrim(p_name),public.normalize_whatsapp(p_whatsapp),nullif(btrim(p_address),''),attempt)
    on conflict(email) do update set owner_id=excluded.owner_id,full_name=excluded.full_name,
      whatsapp=excluded.whatsapp,address=excluded.address,attempt_id=excluded.attempt_id,
      last_attempt_at=now(),delivery_status='sending'
    returning * into invite;
  end if;
  return jsonb_build_object('attempt',attempt,'email',invite.email,'confirmed',confirmed,'resend',p_resend,'user_id',invite.user_id);
end;
$$;

create function bdg_private.finish_admin_owner_invite(p_owner uuid,p_attempt uuid,p_user uuid,p_sent boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
begin
  update bdg_private.admin_owner_invites
  set delivery_status=case when p_sent and user_id is not null and user_id is not distinct from p_user then 'sent' else 'failed' end
  where attempt_id=p_attempt and owner_id=p_owner and delivery_status='sending'
  returning * into invite;
  if not found then return false; end if;
  insert into public.audit_logs(actor_id,action,target_table,target_id,new_data)
  values(p_owner,'admin_owner_invitation','profiles',invite.user_id,
    jsonb_build_object('source','direct','previous_role',null,'requested_role','admin_owner','delivery',invite.delivery_status));
  return invite.delivery_status='sent';
end;
$$;

create function bdg_private.bind_admin_owner_invite()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
  marker text := new.raw_user_meta_data->>'bdg_admin_invitation';
begin
  new.raw_user_meta_data := new.raw_user_meta_data - 'bdg_admin_invitation';
  select * into invite from bdg_private.admin_owner_invites
  where email=lower(btrim(new.email)) and user_id is null and delivery_status='sending'
    and last_attempt_at > now()-interval '5 minutes' for update;
  if not found then return new; end if;
  if marker is distinct from invite.attempt_id::text then
    raise exception 'Alamat email sedang diproses. Silakan coba lagi nanti.';
  end if;
  update bdg_private.admin_owner_invites set user_id=new.id where email=invite.email;
  return new;
end;
$$;
create trigger bdg_bind_admin_owner_invite before insert on auth.users
for each row execute function bdg_private.bind_admin_owner_invite();

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
  phone text;
begin
  select * into invite from bdg_private.admin_owner_invites where user_id=new.id;
  if found then
    -- An invited account has no administrative authorization until it sets a password.
    insert into public.profiles(id,email,full_name,whatsapp,role)
    values(new.id,new.email,invite.full_name,invite.whatsapp,'user') on conflict(id) do nothing;
  else
    phone := public.normalize_whatsapp(coalesce(new.raw_user_meta_data->>'whatsapp',''));
    if phone is null or phone='' then raise exception 'Nomor WhatsApp wajib diisi'; end if;
    insert into public.profiles(id,email,full_name,whatsapp,role)
    values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),phone,'driver') on conflict(id) do nothing;
  end if;
  return new;
end;
$$;

create function bdg_private.activate_admin_owner_invite()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
begin
  if new.email_confirmed_at is null or nullif(new.encrypted_password,'') is null
     or new.encrypted_password is not distinct from old.encrypted_password then return new; end if;
  select * into invite from bdg_private.admin_owner_invites
  where user_id=new.id and activated_at is null and email=lower(new.email) for update;
  if not found then return new; end if;
  update public.profiles set role='admin_owner' where id=new.id and role='user';
  if not found then return new; end if;
  update bdg_private.admin_owner_invites set activated_at=now() where user_id=new.id;
  insert into public.audit_logs(actor_id,action,target_table,target_id,old_data,new_data)
  values(invite.owner_id,'activate_admin_owner_invitation','profiles',new.id,
    '{"role":"user"}','{"role":"admin_owner","source":"direct"}');
  return new;
end;
$$;
create trigger bdg_activate_admin_owner_invite after update of encrypted_password on auth.users
for each row execute function bdg_private.activate_admin_owner_invite();

create function bdg_private.admin_owner_account(p_email text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  result jsonb;
begin
  if auth.uid() is null or public.current_role() is distinct from 'owner' then raise exception 'Hanya Owner'; end if;
  if (select count(*) from auth.users where lower(email)=lower(btrim(p_email)))>1 then
    raise exception 'Ada lebih dari satu akun dengan email ini. Hubungi administrasi.';
  end if;
  select jsonb_build_object('id',u.id,'email',u.email,'name',p.full_name,'whatsapp',p.whatsapp,
    'role',case when i.user_id is not null then 'admin_owner' else coalesce(p.role,'unknown') end,
    'confirmed',u.email_confirmed_at is not null,'pending',i.user_id is not null and i.activated_at is null,
    'partners',coalesce((select jsonb_agg(obj.name order by obj.name) from public.partner_users member
      join public.partners obj on obj.id=member.partner_id where member.user_id=u.id and member.role='partner_admin'),'[]'::jsonb))
  into result from auth.users u left join public.profiles p on p.id=u.id
  left join bdg_private.admin_owner_invites i on i.user_id=u.id
  where lower(u.email)=lower(btrim(p_email));
  return result;
end;
$$;

create function bdg_private.list_admin_owner_accounts()
returns table(id uuid,full_name text,email text,whatsapp text,status text,source text,appointed_at timestamptz,address text)
language sql stable security definer set search_path = '' as $$
  select p.id,p.full_name,u.email::text,p.whatsapp,
    case when p.role='admin_owner' and u.email_confirmed_at is not null then 'Aktif' else 'Menunggu Aktivasi' end,
    case when i.user_id is not null then 'Pendaftaran Langsung oleh Owner' else 'Sumber belum tercatat' end,
    i.created_at,i.address
  from public.profiles p join auth.users u on u.id=p.id
  left join bdg_private.admin_owner_invites i on i.user_id=p.id
  where (p.role='admin_owner' or (p.role='user' and i.user_id is not null))
    and (select auth.uid()) is not null and (select public.current_role())='owner';
$$;

-- The current data model stores a single role. Keep existing Driver/Mitra access until a
-- replacement access model has been approved.
create or replace function public.owner_assign_admin_owner(p_user_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is null or public.current_role() is distinct from 'owner' then
    raise exception 'Hanya Owner yang dapat menunjuk Admin Owner';
  end if;
  raise exception 'Penunjukan akun yang sudah ada menunggu persetujuan mekanisme hak akses.';
end;
$$;

create function public.admin_owner_account(p_email text)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select bdg_private.admin_owner_account(p_email);
$$;
create function public.list_admin_owner_accounts()
returns table(id uuid,full_name text,email text,whatsapp text,status text,source text,appointed_at timestamptz,address text)
language sql stable security invoker set search_path = '' as $$
  select * from bdg_private.list_admin_owner_accounts();
$$;
create function public.prepare_admin_owner_invite(
  p_owner uuid,p_email text,p_name text,p_whatsapp text,p_address text,p_resend boolean
) returns jsonb language sql security invoker set search_path = '' as $$
  select bdg_private.prepare_admin_owner_invite(p_owner,p_email,p_name,p_whatsapp,p_address,p_resend);
$$;
create function public.finish_admin_owner_invite(p_owner uuid,p_attempt uuid,p_user uuid,p_sent boolean)
returns boolean language sql security invoker set search_path = '' as $$
  select bdg_private.finish_admin_owner_invite(p_owner,p_attempt,p_user,p_sent);
$$;
grant usage on schema bdg_private to service_role;
revoke all on function bdg_private.bind_admin_owner_invite(),bdg_private.activate_admin_owner_invite()
  from public,anon,authenticated;
revoke all on function public.prepare_admin_owner_invite(uuid,text,text,text,text,boolean),
 bdg_private.prepare_admin_owner_invite(uuid,text,text,text,text,boolean),
 public.finish_admin_owner_invite(uuid,uuid,uuid,boolean),bdg_private.finish_admin_owner_invite(uuid,uuid,uuid,boolean)
 from public,anon,authenticated,service_role;
grant execute on function public.prepare_admin_owner_invite(uuid,text,text,text,text,boolean),
 bdg_private.prepare_admin_owner_invite(uuid,text,text,text,text,boolean),
 public.finish_admin_owner_invite(uuid,uuid,uuid,boolean),bdg_private.finish_admin_owner_invite(uuid,uuid,uuid,boolean)
 to service_role;
revoke all on function public.admin_owner_account(text),bdg_private.admin_owner_account(text),
 public.list_admin_owner_accounts(),bdg_private.list_admin_owner_accounts() from public,anon,authenticated;
grant execute on function public.admin_owner_account(text),bdg_private.admin_owner_account(text),
 public.list_admin_owner_accounts(),bdg_private.list_admin_owner_accounts() to authenticated;

create function bdg_private.guard_admin_owner_role()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare
  activation_owner name;
begin
  select pg_get_userbyid(proowner) into activation_owner
  from pg_proc where oid='bdg_private.activate_admin_owner_invite()'::regprocedure;
  if current_user is distinct from activation_owner then
    raise exception 'Pemberian hak Admin Owner harus mengikuti alur undangan';
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.guard_admin_owner_role() from public,anon,authenticated;
create trigger bdg_guard_admin_owner_role
before update of role on public.profiles for each row
when (new.role='admin_owner' and old.role is distinct from new.role)
execute function bdg_private.guard_admin_owner_role();
create trigger bdg_guard_admin_owner_insert
before insert on public.profiles for each row
when (new.role='admin_owner')
execute function bdg_private.guard_admin_owner_role();
