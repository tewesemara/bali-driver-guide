create or replace function bdg_private.prepare_admin_owner_invite(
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
    if invite.user_id is null or invite.activated_at is not null or invite.delivery_status='not_required' then raise exception 'Undangan tidak tersedia'; end if;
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

create or replace function bdg_private.bind_admin_owner_invite()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  invite bdg_private.admin_owner_invites%rowtype;
  temporary boolean := coalesce(new.raw_app_meta_data->>'bdg_setup'='admin_owner_password',false);
  marker text := new.raw_user_meta_data->>'bdg_admin_invitation';
begin
  new.raw_user_meta_data := new.raw_user_meta_data - 'bdg_admin_invitation';
  select * into invite from bdg_private.admin_owner_invites
  where email=lower(btrim(new.email)) and user_id is null and delivery_status='sending'
    and last_attempt_at > now()-interval '5 minutes' for update;
  if not found then
    if temporary then raise exception 'Permintaan Admin Owner sudah berakhir.'; end if;
    return new;
  end if;
  if marker is distinct from invite.attempt_id::text then
    raise exception 'Alamat email sedang diproses. Silakan coba lagi nanti.';
  end if;
  if temporary then
    if not exists (select 1 from public.profiles where id=invite.owner_id and role='owner') then
      raise exception 'Hanya Owner dapat membuat Admin Owner.';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('admin-owner-phone:'||invite.whatsapp,0));
    if invite.whatsapp !~ '^628[1-9][0-9]{7,10}$' or exists (
      select 1 from public.profiles where whatsapp=invite.whatsapp
    ) then
      raise exception 'Nomor WhatsApp tidak valid atau sudah digunakan.';
    end if;
    insert into public.audit_logs(actor_id,action,target_table,target_id,new_data)
    values(invite.owner_id,'create_admin_owner','profiles',new.id,
      jsonb_build_object('requested_role','admin_owner','email_verification','unverified'));
  end if;
  update bdg_private.admin_owner_invites
  set user_id=new.id, delivery_status=case when temporary then 'not_required' else delivery_status end
  where email=invite.email;
  return new;
end;
$$;
create or replace function bdg_private.list_admin_owner_accounts()
returns table(id uuid,full_name text,email text,whatsapp text,status text,source text,appointed_at timestamptz,address text)
language sql stable security definer set search_path = '' as $$
  select p.id,p.full_name,u.email::text,p.whatsapp,
    case when p.role='admin_owner' and u.email_confirmed_at is not null then 'Aktif' else 'Menunggu Aktivasi' end,
    case when i.delivery_status='not_required' then 'Password Sementara oleh Owner'
         when i.user_id is not null then 'Pendaftaran Langsung oleh Owner' else 'Sumber belum tercatat' end,
    i.created_at,case when m.user_id is not null then m.address else i.address end
  from public.profiles p join auth.users u on u.id=p.id
  left join bdg_private.admin_owner_invites i on i.user_id=p.id
  left join bdg_private.admin_owner_management m on m.user_id=p.id
  where (p.role='admin_owner' or (p.role='user' and i.user_id is not null))
    and m.revoked_at is null and (select public.current_role())='owner';
$$;

-- Block alternate identity linking to an unverified privileged account.
create function bdg_private.guard_temporary_admin_identity()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.provider <> 'email' and exists (
    select 1 from auth.users u where u.id=new.user_id
      and u.raw_app_meta_data->>'bdg_setup'='admin_owner_password'
      and u.raw_app_meta_data->>'bdg_email_verification'='unverified'
  ) then
    raise exception 'Verifikasi alamat email sebelum menautkan identitas lain.';
  end if;
  return new;
end;
$$;
revoke all on function bdg_private.guard_temporary_admin_identity() from public,anon,authenticated;
create trigger bdg_guard_temporary_admin_identity before insert on auth.identities
  for each row execute function bdg_private.guard_temporary_admin_identity();
