create table bdg_private.partner_onboarding (
  email text primary key,
  attempt_id uuid not null unique,
  actor_id uuid not null,
  existing_partner_id uuid references public.partners(id) on delete cascade,
  partner_id uuid unique references public.partners(id) on delete cascade,
  user_id uuid unique references auth.users(id) on delete cascade,
  details jsonb not null,
  delivery text not null check (delivery in ('sending','sent','failed')),
  attempted_at timestamptz not null default now(),
  activated_at timestamptz
);
create unique index partner_onboarding_existing_idx
  on bdg_private.partner_onboarding(existing_partner_id);
alter table bdg_private.partner_onboarding enable row level security;
revoke all on bdg_private.partner_onboarding from public, anon, authenticated;

-- Only the Edge Function can reserve an account. Its actor is the ID returned by Auth.
create function bdg_private.prepare_partner_onboarding(
  p_actor uuid, p_action text, p_partner_id uuid, p_details jsonb
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  entry bdg_private.partner_onboarding%rowtype;
  partner public.partners%rowtype;
  address_email text;
  data jsonb;
  phone text;
  attempt uuid := gen_random_uuid();
  confirmed boolean := false;
begin
  if not exists (select 1 from public.profiles where id=p_actor and role in ('owner','admin_owner')) then
    raise exception using errcode='42501', message='Akses ditolak.';
  end if;
  if p_action is null or p_action not in ('create','existing','resend')
     or (p_action='create') <> (p_partner_id is null) then
    raise exception 'Permintaan tidak valid.';
  end if;

  if p_partner_id is not null then
    select * into partner from public.partners where id=p_partner_id for update;
    if not found or partner.status not in ('pending','approved') then
      raise exception 'Tindakan ini tidak tersedia untuk Mitra tersebut.';
    end if;
  end if;
  if p_action='resend' then
    select * into entry from bdg_private.partner_onboarding where partner_id=p_partner_id for update;
    if entry.user_id is null or entry.activated_at is not null
       or entry.email is distinct from lower(btrim(p_details->>'email')) then
      raise exception 'Aktivasi tidak tersedia.';
    end if;
    select email_confirmed_at is not null into confirmed
      from auth.users where id=entry.user_id and lower(email)=entry.email;
    if not found or not exists (
      select 1 from public.partner_users m join public.profiles p on p.id=m.user_id
      where m.partner_id=p_partner_id and m.user_id=entry.user_id
        and m.role='partner_admin' and p.role='partner_admin'
    ) then raise exception 'Akun Admin Mitra tidak ditemukan.'; end if;
    if entry.attempted_at > now()-interval '60 seconds' then
      raise exception using errcode='55P03', message='Tunggu satu menit sebelum mengirim ulang email.';
    end if;
    update bdg_private.partner_onboarding set attempt_id=attempt,actor_id=p_actor,delivery='sending',attempted_at=now()
      where email=entry.email returning * into entry;
  else
    if p_action='existing' and exists (select 1 from public.partner_users where partner_id=p_partner_id) then
      raise exception using errcode='23505', message='Mitra sudah memiliki akun.';
    end if;
    data := case when p_action='existing' then to_jsonb(partner) else p_details end;
    address_email := lower(btrim(data->>'email'));
    if p_action='existing' and address_email is distinct from lower(btrim(p_details->>'email')) then
      raise exception 'Email Mitra berubah. Muat ulang daftar.';
    end if;
    if address_email is null or length(address_email)>254
       or address_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
      raise exception 'Masukkan email yang valid.';
    end if;
    phone := public.normalize_whatsapp(data->>'phone');
    if phone is null or phone !~ '^628[1-9][0-9]{7,10}$' then
      raise exception 'Masukkan nomor WhatsApp Indonesia yang valid.';
    end if;
    if coalesce(length(btrim(data->>'name')),0) not between 1 and 150
       or coalesce(length(btrim(data->>'kabupaten')),0) not between 1 and 100
       or coalesce(length(btrim(data->>'address')),0) not between 1 and 300
       or coalesce(length(btrim(data->>'contact_name')),0) not between 1 and 150 then
      raise exception 'Nama objek wisata, Kabupaten/Kota, alamat, dan nama Admin Mitra wajib diisi dengan benar.';
    end if;
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('partner-onboarding:'||address_email,0));
    select * into entry from bdg_private.partner_onboarding where email=address_email for update;
    if entry.user_id is not null or exists (select 1 from auth.users where lower(email)=address_email)
       or exists (select 1 from public.partners
         where lower(btrim(email))=address_email and id is distinct from p_partner_id) then
      raise exception using errcode='23505', message='Email sudah terdaftar. Gunakan email khusus Admin Mitra.';
    end if;
    if entry.existing_partner_id is distinct from p_partner_id and entry.attempt_id is not null then
      raise exception using errcode='23505', message='Email sedang digunakan untuk Mitra lain.';
    end if;
    if entry.delivery='sending' and entry.attempted_at > now()-interval '60 seconds' then
      raise exception using errcode='55P03', message='Pembuatan akun sedang diproses. Muat ulang daftar sebelum mencoba lagi.';
    end if;
    -- A reservation whose Auth operation failed can be replaced without creating a partner.
    if p_partner_id is not null then
      delete from bdg_private.partner_onboarding where existing_partner_id=p_partner_id
        and email<>address_email and user_id is null;
    end if;
    insert into bdg_private.partner_onboarding(email,attempt_id,actor_id,existing_partner_id,details,delivery)
      values(address_email,attempt,p_actor,p_partner_id,jsonb_build_object(
        'name',btrim(data->>'name'),'address',btrim(data->>'address'),'kabupaten',btrim(data->>'kabupaten'),
        'contact_name',btrim(data->>'contact_name'),'phone',phone),'sending')
      on conflict(email) do update set attempt_id=excluded.attempt_id,actor_id=excluded.actor_id,
        details=excluded.details,delivery='sending',attempted_at=now()
      returning * into entry;
  end if;
  return jsonb_build_object('attempt',entry.attempt_id,'email',entry.email,'user_id',entry.user_id,'confirmed',confirmed);
end;
$$;

create function bdg_private.finish_partner_onboarding(p_attempt uuid, p_sent boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare entry bdg_private.partner_onboarding%rowtype;
begin
  update bdg_private.partner_onboarding
    set delivery=case when p_sent and user_id is not null then 'sent' else 'failed' end
    where attempt_id=p_attempt and delivery='sending' returning * into entry;
  if not found then return null; end if;
  if entry.user_id is null then
    delete from bdg_private.partner_onboarding where attempt_id=p_attempt;
  else
    insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
    values(entry.actor_id,entry.partner_id,'partner_activation_email','profiles',entry.user_id,
      jsonb_build_object('delivery',entry.delivery));
  end if;
  return jsonb_build_object('partner_id',entry.partner_id,'sent',entry.delivery='sent');
end;
$$;

create function public.prepare_partner_onboarding(
  p_actor uuid, p_action text, p_partner_id uuid, p_details jsonb
) returns jsonb language sql security invoker set search_path = '' as $$
  select bdg_private.prepare_partner_onboarding(p_actor,p_action,p_partner_id,p_details);
$$;
create function public.finish_partner_onboarding(p_attempt uuid, p_sent boolean)
returns jsonb language sql security invoker set search_path = '' as $$
  select bdg_private.finish_partner_onboarding(p_attempt,p_sent);
$$;
revoke all on function public.prepare_partner_onboarding(uuid,text,uuid,jsonb),
  public.finish_partner_onboarding(uuid,boolean),bdg_private.prepare_partner_onboarding(uuid,text,uuid,jsonb),
  bdg_private.finish_partner_onboarding(uuid,boolean) from public, anon, authenticated;
grant execute on function public.prepare_partner_onboarding(uuid,text,uuid,jsonb),
  public.finish_partner_onboarding(uuid,boolean),bdg_private.prepare_partner_onboarding(uuid,text,uuid,jsonb),
  bdg_private.finish_partner_onboarding(uuid,boolean) to service_role;
grant usage on schema bdg_private to service_role;

-- GoTrue applies admin app_metadata after INSERT. A private one-time reservation
-- authenticates the marker in the INSERT, then the marker is stripped from user metadata.
create function bdg_private.bind_partner_onboarding()
returns trigger language plpgsql security definer set search_path = '' as $$
declare marker text := new.raw_user_meta_data->>'bdg_partner_attempt';
begin
  new.raw_user_meta_data := new.raw_user_meta_data - 'bdg_partner_attempt';
  new.raw_app_meta_data := new.raw_app_meta_data - 'bdg_partner_attempt';
  if marker is not null and exists (
    select 1 from bdg_private.partner_onboarding
      where email=lower(new.email) and attempt_id::text=marker and user_id is null
        and delivery='sending' and attempted_at > now()-interval '5 minutes'
  ) then
    new.raw_app_meta_data := coalesce(new.raw_app_meta_data,'{}'::jsonb) ||
      jsonb_build_object('bdg_partner_attempt',marker);
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.bind_partner_onboarding() from public,anon,authenticated;
create trigger bdg_bind_partner_onboarding before insert on auth.users
  for each row execute function bdg_private.bind_partner_onboarding();

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
  entry bdg_private.partner_onboarding%rowtype;
  destination uuid;
  phone text;
begin
  if new.raw_app_meta_data ? 'bdg_partner_attempt' then
    select * into entry from bdg_private.partner_onboarding
      where email=lower(new.email) and attempt_id::text=new.raw_app_meta_data->>'bdg_partner_attempt'
        and user_id is null and delivery='sending' and attempted_at > now()-interval '5 minutes';
    if not found then raise exception 'Permintaan pembuatan akun Mitra sudah berakhir.'; end if;
    if not exists (select 1 from public.profiles where id=entry.actor_id and role in ('owner','admin_owner')) then
      raise exception 'Akses ditolak.';
    end if;
    destination := entry.existing_partner_id;
    if destination is null then
      insert into public.partners(name,address,kabupaten,contact_name,phone,email,status,created_by)
      values(entry.details->>'name',entry.details->>'address',entry.details->>'kabupaten',
        entry.details->>'contact_name',entry.details->>'phone',entry.email,'pending',entry.actor_id)
      returning id into destination;
    else
      perform 1 from public.partners where id=destination and lower(btrim(email))=entry.email
        and status in ('pending','approved') for update;
      if not found or exists (select 1 from public.partner_users where partner_id=destination) then
        raise exception 'Data Mitra berubah. Muat ulang daftar.';
      end if;
    end if;
    update bdg_private.partner_onboarding set user_id=new.id,partner_id=destination
      where attempt_id=entry.attempt_id and user_id is null and delivery='sending';
    if not found then raise exception 'Permintaan pembuatan akun Mitra sudah berubah.'; end if;
    insert into public.profiles(id,email,full_name,whatsapp,role)
      values(new.id,new.email,entry.details->>'contact_name',entry.details->>'phone','partner_admin');
    insert into public.partner_users(partner_id,user_id,role,created_by)
      values(destination,new.id,'partner_admin',entry.actor_id);
    insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
      values(entry.actor_id,destination,'create_partner_admin','profiles',new.id,
        jsonb_build_object('role','partner_admin','existing_partner',entry.existing_partner_id is not null));
    return new;
  end if;

  select * into invite from bdg_private.admin_owner_invites where user_id=new.id;
  if found then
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

create function bdg_private.activate_partner_account()
returns trigger language plpgsql security definer set search_path = '' as $$
declare account bdg_private.partner_onboarding%rowtype;
begin
  if new.email_confirmed_at is null or nullif(new.encrypted_password,'') is null
     or new.encrypted_password is not distinct from old.encrypted_password then
    return new;
  end if;
  update bdg_private.partner_onboarding set activated_at=now()
    where user_id=new.id and email=lower(new.email) and activated_at is null
    returning * into account;
  if found then
    insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id)
      values(new.id,account.partner_id,'activate_partner_admin','profiles',new.id);
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.activate_partner_account() from public, anon, authenticated;
create trigger bdg_activate_partner_account after update of encrypted_password
  on auth.users for each row execute function bdg_private.activate_partner_account();

create or replace function public.is_partner_admin(p_partner_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.partner_users m
    where m.partner_id=p_partner_id and m.user_id=(select auth.uid()) and m.role='partner_admin'
      and not exists (select 1 from bdg_private.partner_onboarding a
        where a.user_id=m.user_id and (a.activated_at is null or not exists (
          select 1 from public.partners p where p.id=m.partner_id and p.status in ('approved','suspended')
        )))
  );
$$;

create function bdg_private.partner_account_states(p_ids uuid[])
returns table(partner_id uuid, email text, state text)
language sql stable security definer set search_path = '' as $$
  select p.id,a.email,
    case when a.activated_at is not null then 'active'
         when u.email_confirmed_at is not null then 'password_required'
         when a.delivery='failed' then 'email_failed'
         when a.user_id is not null then 'unconfirmed'
         when exists (select 1 from public.partner_users m where m.partner_id=p.id and m.role='partner_admin')
           then 'legacy_linked'
         when exists (select 1 from public.partner_users m where m.partner_id=p.id) then 'legacy_member'
         else 'no_account' end
  from public.partners p
  left join bdg_private.partner_onboarding a on a.partner_id=p.id
  left join auth.users u on u.id=a.user_id
  where p.id=any(p_ids) and (
    exists (select 1 from public.profiles where id=(select auth.uid()) and role in ('owner','admin_owner'))
    or (a.user_id=(select auth.uid()) and cardinality(p_ids)=1)
  );
$$;
create function public.partner_account_states(p_ids uuid[])
returns table(partner_id uuid, email text, state text)
language sql stable security invoker set search_path = '' as $$
  select * from bdg_private.partner_account_states(p_ids);
$$;
revoke all on function bdg_private.partner_account_states(uuid[]),public.partner_account_states(uuid[])
  from public,anon,authenticated;
grant execute on function bdg_private.partner_account_states(uuid[]),public.partner_account_states(uuid[])
  to authenticated;

revoke execute on function public.staff_register_partner(text,text,text,text,text,text),
  public.staff_link_partner_admin(uuid,text),bdg_private.staff_link_partner_admin(uuid,text)
  from public,anon,authenticated;
