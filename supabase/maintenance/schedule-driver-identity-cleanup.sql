-- Run after enabling Supabase Cron and pg_net, deploying driver-identity-cleanup,
-- and storing its scheduler secret in Vault under bdg_identity_cleanup_secret.
-- The same value must be configured as BDG_IDENTITY_CLEANUP_SECRET in the function.
do $$
begin
  if not exists (select 1 from vault.decrypted_secrets where name = 'bdg_identity_cleanup_secret') then
    raise exception 'Vault secret bdg_identity_cleanup_secret is required';
  end if;
end;
$$;

select cron.schedule(
  'bdg-driver-identity-cleanup',
  '*/15 * * * *',
  $job$
  select net.http_post(
    url := 'https://wssbbcygkikepyhzudvf.supabase.co/functions/v1/driver-identity-cleanup',
    headers := jsonb_build_object(
      'Content-Type','application/json',
      'Authorization','Bearer ' || (
        select decrypted_secret from vault.decrypted_secrets where name = 'bdg_identity_cleanup_secret'
      )
    ),
    body := '{}'::jsonb
  );
  $job$
);
