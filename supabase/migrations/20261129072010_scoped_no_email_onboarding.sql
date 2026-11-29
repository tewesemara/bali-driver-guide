alter table bdg_private.partner_onboarding drop constraint partner_onboarding_delivery_check;
alter table bdg_private.partner_onboarding add constraint partner_onboarding_delivery_check
  check (delivery in ('sending','sent','failed','not_required'));

create or replace function bdg_private.finish_partner_onboarding(p_attempt uuid, p_sent boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare entry bdg_private.partner_onboarding%rowtype;
begin
  update bdg_private.partner_onboarding
    set delivery=case when user_id is not null and details->>'temporary_password'='true' then 'not_required'
                  when p_sent and user_id is not null then 'sent' else 'failed' end
    where attempt_id=p_attempt and delivery='sending' returning * into entry;
  if not found then return null; end if;
  if entry.user_id is null then
    delete from bdg_private.partner_onboarding where attempt_id=p_attempt;
  elsif entry.delivery<>'not_required' then
    insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id,new_data)
    values(entry.actor_id,entry.partner_id,'partner_activation_email','profiles',entry.user_id,
      jsonb_build_object('delivery',entry.delivery));
  end if;
  return jsonb_build_object('partner_id',entry.partner_id,'sent',entry.delivery='sent');
end;
$$;

create or replace function bdg_private.prepare_partner_onboarding(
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
    if entry.user_id is null or entry.activated_at is not null or entry.details->>'temporary_password'='true'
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
        'contact_name',btrim(data->>'contact_name'),'phone',phone,'temporary_password',p_details->>'setup'='password'),'sending')
      on conflict(email) do update set attempt_id=excluded.attempt_id,actor_id=excluded.actor_id,
        details=excluded.details,delivery='sending',attempted_at=now()
      returning * into entry;
  end if;
  return jsonb_build_object('attempt',entry.attempt_id,'email',entry.email,'user_id',entry.user_id,'confirmed',confirmed);
end;
$$;

create or replace function bdg_private.activate_partner_account()
returns trigger language plpgsql security definer set search_path = '' as $$
declare account bdg_private.partner_onboarding%rowtype;
begin
  if new.email_confirmed_at is null or nullif(new.encrypted_password,'') is null
     or new.encrypted_password is not distinct from old.encrypted_password then
    return new;
  end if;
  update bdg_private.partner_onboarding set activated_at=now()
    where user_id=new.id and email=lower(new.email) and activated_at is null
      and coalesce(details->>'temporary_password','false')<>'true'
    returning * into account;
  if found then
    insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id)
      values(new.id,account.partner_id,'activate_partner_admin','profiles',new.id);
  end if;
  return new;
end;
$$;
create or replace function public.is_partner_admin(p_partner_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.partner_users m
    where m.partner_id=p_partner_id and m.user_id=(select auth.uid()) and m.role='partner_admin'
      and not exists (select 1 from bdg_private.partner_onboarding a
        where a.user_id=m.user_id and (a.activated_at is null
          or (a.details->>'temporary_password'='true' and not exists (
            select 1 from auth.sessions s where s.user_id=m.user_id
              and s.id::text=(select auth.jwt()->>'session_id') and s.created_at>=a.activated_at
          )) or not exists (
          select 1 from public.partners p where p.id=m.partner_id and p.status in ('approved','suspended')
        )))
  );
$$;

create or replace function bdg_private.partner_account_states(p_ids uuid[])
returns table(partner_id uuid, email text, state text)
language sql stable security definer set search_path = '' as $$
  select p.id,a.email,
    case when a.activated_at is not null then 'active'
         when a.details->>'temporary_password'='true' then 'temporary_password'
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
create table bdg_private.driver_signup_limits (
  bucket text not null,
  period timestamptz not null,
  attempts integer not null,
  primary key(bucket,period)
);
alter table bdg_private.driver_signup_limits enable row level security;
revoke all on bdg_private.driver_signup_limits from public,anon,authenticated;

create function bdg_private.limit_driver_signup(p_source text,p_email text,p_phone text)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  window_start timestamptz := date_bin('15 minutes',now(),'2000-01-01');
  value text;
  n integer;
  cap integer;
  allowed boolean := true;
begin
  if p_source is null or length(p_source)>128 or p_email is null or length(p_email)>254
     or p_phone is null or length(p_phone)>20 then return false; end if;
  delete from bdg_private.driver_signup_limits where period < window_start-interval '1 hour';
  for value,cap in select * from (values
    ('project',120), ('network:'||md5(p_source),20), ('email:'||md5(p_email),4), ('phone:'||md5(p_phone),4)
  ) as limits(key,maximum) loop
    insert into bdg_private.driver_signup_limits(bucket,period,attempts) values(value,window_start,1)
    on conflict(bucket,period) do update set attempts=least(121,driver_signup_limits.attempts+1)
    returning attempts into n;
    allowed := allowed and n<=cap;
  end loop;
  return allowed;
end;
$$;

create function bdg_private.finish_partner_password_setup(p_user uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare account bdg_private.partner_onboarding%rowtype;
begin
  update bdg_private.partner_onboarding set activated_at=clock_timestamp()
    where user_id=p_user and activated_at is null and details->>'temporary_password'='true'
    returning * into account;
  if not found then return false; end if;
  insert into public.audit_logs(actor_id,partner_id,action,target_table,target_id)
    values(p_user,account.partner_id,'activate_partner_admin','profiles',p_user);
  return true;
end;
$$;

create function public.limit_driver_signup(p_source text,p_email text,p_phone text)
returns boolean language sql security invoker set search_path='' as $$
  select bdg_private.limit_driver_signup(p_source,p_email,p_phone);
$$;
create function public.finish_partner_password_setup(p_user uuid)
returns boolean language sql security invoker set search_path='' as $$
  select bdg_private.finish_partner_password_setup(p_user);
$$;
revoke all on function public.limit_driver_signup(text,text,text),bdg_private.limit_driver_signup(text,text,text),
  public.finish_partner_password_setup(uuid),bdg_private.finish_partner_password_setup(uuid) from public,anon,authenticated;
grant execute on function public.limit_driver_signup(text,text,text),bdg_private.limit_driver_signup(text,text,text),
  public.finish_partner_password_setup(uuid),bdg_private.finish_partner_password_setup(uuid) to service_role;

-- Native recovery and magic-link login share recovery_token. Auto-confirmation
-- cannot turn an unverified address into authorization to reclaim an account.
create function bdg_private.guard_unverified_email_auth()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if old.raw_app_meta_data->>'bdg_email_verification'='unverified'
     and new.recovery_token is distinct from old.recovery_token
     and nullif(new.recovery_token,'') is not null then
    raise exception 'Alamat email belum diverifikasi untuk pemulihan akun.';
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.guard_unverified_email_auth() from public,anon,authenticated;
create trigger bdg_guard_unverified_email_auth before update of recovery_token on auth.users
  for each row execute function bdg_private.guard_unverified_email_auth();
