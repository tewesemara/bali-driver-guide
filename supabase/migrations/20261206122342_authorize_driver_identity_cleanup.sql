do $$
begin
  if not exists (select 1 from vault.secrets where name = 'bdg_identity_cleanup_secret') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'), 'bdg_identity_cleanup_secret'
    );
  end if;
end;
$$;

create function bdg_private.authorize_driver_identity_cleanup(p_token text)
returns boolean language sql stable security definer set search_path = '' as $$
  select p_token ~ '^[a-f0-9]{64}$' and exists (
    select 1 from vault.decrypted_secrets
    where name = 'bdg_identity_cleanup_secret'
      and extensions.digest(decrypted_secret, 'sha256') = extensions.digest(p_token, 'sha256')
  );
$$;
create function public.authorize_driver_identity_cleanup(p_token text)
returns boolean language sql stable security invoker set search_path = '' as $$
  select bdg_private.authorize_driver_identity_cleanup(p_token);
$$;
revoke all on function bdg_private.authorize_driver_identity_cleanup(text),
  public.authorize_driver_identity_cleanup(text) from public, anon, authenticated;
grant usage on schema bdg_private to service_role;
grant execute on function bdg_private.authorize_driver_identity_cleanup(text),
  public.authorize_driver_identity_cleanup(text) to service_role;
