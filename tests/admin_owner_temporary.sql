-- Run as postgres against an isolated copy with BDG migrations applied.
begin;

do $$
declare
  owner_id uuid := gen_random_uuid();
  nominee uuid := gen_random_uuid();
  reservation jsonb;
begin
  insert into auth.users(id,email,raw_user_meta_data)
    values(owner_id,'owner-fixture@example.test','{"full_name":"Fixture Owner","whatsapp":"081234564001"}');
  update public.profiles set role='owner' where id=owner_id;

  begin
    perform public.prepare_admin_owner_invite(gen_random_uuid(),'blocked@example.test','Blocked',
      '6281234564002','Gianyar',false);
    raise exception 'non-owner unexpectedly created an invitation';
  exception when others then
    if sqlerrm not like 'Hanya Owner%' then raise; end if;
  end;

  reservation := public.prepare_admin_owner_invite(owner_id,'temporary@example.test',
    'Temporary Admin','+62 812-3456-4002','Gianyar',false);

  insert into auth.users(id,email,email_confirmed_at,encrypted_password,raw_app_meta_data,raw_user_meta_data)
  values(nominee,'temporary@example.test',now(),'fixture-initial-hash',
    '{"provider":"email","bdg_setup":"admin_owner_password","bdg_email_verification":"unverified"}',
    jsonb_build_object('bdg_admin_invitation',reservation->>'attempt'));

  if (select role from public.profiles where id=nominee) is distinct from 'user' then
    raise exception 'temporary admin already has access';
  end if;
  if not exists (select 1 from public.audit_logs
    where actor_id=owner_id and target_id=nominee and action='create_admin_owner') then
    raise exception 'creation audit is missing';
  end if;
  if (select delivery_status from bdg_private.admin_owner_invites where user_id=nominee) is distinct from 'not_required' then
    raise exception 'temporary account uses email delivery';
  end if;

  begin
    update auth.users set recovery_token='fixture-recovery' where id=nominee;
    raise exception 'unverified account unexpectedly got a recovery token';
  exception when others then
    if sqlerrm not like 'Alamat email belum diverifikasi%' then raise; end if;
  end;

  begin
    insert into auth.identities(id,provider_id,user_id,provider,identity_data)
      values(gen_random_uuid(),'fixture-provider-id',nominee,'google','{}');
    raise exception 'unverified account unexpectedly linked another identity';
  exception when others then
    if sqlerrm not like 'Verifikasi alamat email%' then raise; end if;
  end;

  update auth.users set encrypted_password='fixture-changed-hash' where id=nominee;
  if (select role from public.profiles where id=nominee) is distinct from 'admin_owner' then
    raise exception 'password change did not activate role';
  end if;

  reservation := public.prepare_admin_owner_invite(owner_id,'duplicate-phone@example.test',
    'Duplicate Phone','081234564002','Gianyar',false);
  begin
    insert into auth.users(id,email,email_confirmed_at,encrypted_password,raw_app_meta_data,raw_user_meta_data)
    values(gen_random_uuid(),'duplicate-phone@example.test',now(),'fixture-initial-hash',
      '{"bdg_setup":"admin_owner_password","bdg_email_verification":"unverified"}',
      jsonb_build_object('bdg_admin_invitation',reservation->>'attempt'));
    raise exception 'duplicate phone unexpectedly created an account';
  exception when others then
    if sqlerrm not like 'Nomor WhatsApp tidak valid atau sudah digunakan%' then raise; end if;
  end;
  if exists(select 1 from auth.users where email='duplicate-phone@example.test') then
    raise exception 'failed transaction left an orphan';
  end if;
end;
$$;

rollback;
