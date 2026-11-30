-- Run in a transaction after applying the migration. All fixtures roll back.
create function pg_temp.subscription_assert(ok boolean, description text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'FAILED: %', description; end if;
end;
$$;
grant execute on function pg_temp.subscription_assert(boolean,text) to authenticated, service_role;

select set_config('bdg_test.sandbox_paid_before', (
  select count(*)::text from public.subscription_payments where environment='sandbox' and status='paid'
), true);
select set_config('bdg_test.production_paid_before', (
  select count(*)::text from public.subscription_payments where environment='production' and status='paid'
), true);

insert into auth.users(id,email,raw_user_meta_data,email_confirmed_at) values
('11111111-a1f5-440e-b4cb-68b004693001','bdg-test-sub-one@example.test','{"full_name":"Test Driver","whatsapp":"081900931874"}',now()),
('11111111-a1f5-440e-b4cb-68b004693002','bdg-test-sub-two@example.test','{"full_name":"Other Driver","whatsapp":"081900931875"}',now());
insert into bdg_private.subscription_sandbox_testers(driver_id)
select id from public.drivers where user_id='11111111-a1f5-440e-b4cb-68b004693001';
select pg_temp.subscription_assert((select count(*)=1 from bdg_private.subscription_sandbox_testers t join public.drivers d on d.id=t.driver_id where d.user_id='11111111-a1f5-440e-b4cb-68b004693001'),'sandbox allowlist fixture');

set local role service_role;
select pg_temp.subscription_assert((select count(*)=3 from public.subscription_plans where active and months in (1,6,12)), 'three paid plans');

do $$
declare
  p public.subscription_payments;
  repeated public.subscription_payments;
  previous_end timestamptz;
  plan public.subscription_plans;
  req uuid;
  check_time timestamptz;
  status text;
begin
  for plan in select * from public.subscription_plans where months in (1,6,12) order by months loop
    req := gen_random_uuid();
    p := public.create_subscription_checkout('11111111-a1f5-440e-b4cb-68b004693001',plan.id,req);
    repeated := public.create_subscription_checkout('11111111-a1f5-440e-b4cb-68b004693001',plan.id,req);
    perform pg_temp.subscription_assert(p.id=repeated.id and p.amount=plan.sale_price and p.environment='sandbox','checkout snapshot and idempotency');
    begin
      perform public.apply_subscription_payment(p.order_id,p.amount+1,'paid','test','mismatch-'||p.id,clock_timestamp(),'test');
      raise exception 'bad amount accepted';
    exception when raise_exception then
      if sqlerrm <> 'Identitas transaksi berbeda' then raise; end if;
    end;
    check_time := clock_timestamp();
    perform public.apply_subscription_payment(p.order_id,p.amount,'pending','test',p.id::text,check_time,'test');
    perform pg_temp.subscription_assert(not exists(select from public.driver_subscriptions where payment_id=p.id),'pending grants nothing');
    perform public.apply_subscription_payment(p.order_id,p.amount,'paid','test',p.id::text,check_time,'test');
    perform public.apply_subscription_payment(p.order_id,p.amount,'paid','test',p.id::text,check_time,'test');
    perform public.apply_subscription_payment(p.order_id,p.amount,'pending','test',p.id::text,check_time,'test');
    perform pg_temp.subscription_assert((select count(*)=1 and min(starts_at)=coalesce(previous_end,now())
      and min(ends_at)=min(starts_at)+make_interval(months=>plan.months)
      from public.driver_subscriptions where payment_id=p.id),'paid once, calendar months, concurrent renewal lock');
    select ends_at into previous_end from public.driver_subscriptions where payment_id=p.id;
  end loop;
  perform public.apply_subscription_payment(p.order_id,p.amount,'partial_refund','test',p.id::text,clock_timestamp(),'test');
  perform pg_temp.subscription_assert((select revoked_at is null from public.driver_subscriptions where payment_id=p.id), 'partial refund retains access');
  perform public.apply_subscription_payment(p.order_id,p.amount,'refund','test',p.id::text,clock_timestamp(),'test');
  perform public.apply_subscription_payment(p.order_id,p.amount,'paid','test',p.id::text,clock_timestamp(),'test');
  perform pg_temp.subscription_assert((select revoked_at is not null from public.driver_subscriptions where payment_id=p.id),'full refund revokes and is terminal');
  foreach status in array array['deny','cancel','expire','failure','challenge'] loop
    insert into public.subscription_payments(order_id,driver_id,plan_id,request_id,plan_name,months,amount,environment)
    values(gen_random_uuid()::text,p.driver_id,p.plan_id,gen_random_uuid(),p.plan_name,p.months,p.amount,'sandbox')
    returning * into repeated;
    perform public.apply_subscription_payment(repeated.order_id,repeated.amount,status,'test',repeated.id::text,clock_timestamp(),'test');
    perform pg_temp.subscription_assert(not exists(select from public.driver_subscriptions where payment_id=repeated.id),'no access for '||status);
  end loop;
end;
$$;

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-a1f5-440e-b4cb-68b004693001',true);
select pg_temp.subscription_assert((public.subscription_access()->>'sandbox_until') is not null,'tester sandbox entitlement');
select pg_temp.subscription_assert((public.subscription_access()->>'production_until') is null and not public.subscription_history_allowed(),'sandbox never grants production entitlement');
select pg_temp.subscription_assert((select count(id)=8 from public.subscription_payments),'driver reads their payment history');
select pg_temp.subscription_assert(not has_column_privilege('authenticated','public.subscription_payments','checkout_url','select')
  and not has_table_privilege('authenticated','public.subscription_payments','update'),'driver cannot read checkout URL or change payment');
select pg_temp.subscription_assert(not has_function_privilege('authenticated','public.apply_subscription_payment(text,integer,text,text,text,timestamptz,text)','execute'),'driver cannot activate Premium');
do $$
begin
  update public.subscription_plans set sale_price=1000 where months=1;
  if found then raise exception 'driver changed price'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','11111111-a1f5-440e-b4cb-68b004693002',true);
select pg_temp.subscription_assert((select count(id)=0 from public.subscription_payments),'other driver cannot read payments');
select pg_temp.subscription_assert(public.subscription_history_allowed(),'existing non-test drivers retain access during Sandbox rollout');
reset role;
insert into auth.users(id,email,raw_user_meta_data) values
('11111111-a1f5-440e-b4cb-68b004693003','bdg-test-sub-owner@example.test','{"full_name":"Subscription Owner","whatsapp":"081900931876"}');
update public.profiles set role='owner' where id='11111111-a1f5-440e-b4cb-68b004693003';
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-a1f5-440e-b4cb-68b004693003',true);
update public.subscription_plans set regular_price=25000,sale_price=25000 where months=1;
update public.subscription_plans set active=false where months=6;
select pg_temp.subscription_assert((select sale_price=25000 from public.subscription_plans where months=1),'owner can change price');
select pg_temp.subscription_assert((select count(id)=1 from public.subscription_payments where months=1 and amount=20000 and status='paid'
  and driver_id=(select id from public.drivers where user_id='11111111-a1f5-440e-b4cb-68b004693001')),'snapshot survives price change');
select pg_temp.subscription_assert((public.subscription_owner_summary('sandbox')->>'paid')::integer=current_setting('bdg_test.sandbox_paid_before')::integer+2,'owner sandbox summary');
select pg_temp.subscription_assert((public.subscription_owner_summary('production')->>'paid')::integer=current_setting('bdg_test.production_paid_before')::integer,'owner production summary isolation');
reset role;
set local role service_role;
do $$
begin
  perform public.create_subscription_checkout('11111111-a1f5-440e-b4cb-68b004693001',
    (select id from public.subscription_plans where months=6),gen_random_uuid());
  raise exception 'inactive plan accepted';
exception when no_data_found then null;
end;
$$;
reset role;
select set_config('request.jwt.claim.sub','11111111-a1f5-440e-b4cb-68b004693002',true);
update bdg_private.subscription_rollout set enforce_production=true;
set local role authenticated;
select pg_temp.subscription_assert(not public.subscription_history_allowed(),'production gate locks free driver when enabled');
reset role;
update public.driver_subscriptions
set starts_at=starts_at-interval '2 years', ends_at=ends_at-interval '2 years'
where driver_id=(select id from public.drivers where user_id='11111111-a1f5-440e-b4cb-68b004693001');
update public.subscription_payments set created_at=created_at-interval '2 years'
where driver_id=(select id from public.drivers where user_id='11111111-a1f5-440e-b4cb-68b004693001');
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-a1f5-440e-b4cb-68b004693001',true);
select pg_temp.subscription_assert((public.subscription_access()->>'sandbox_until') is null,'expired subscription returns to Free');
select pg_temp.subscription_assert((select count(id)=8 from public.subscription_payments),'expiry retains payments');
set local role service_role;
do $$
declare
  payment public.subscription_payments;
begin
  payment := public.create_subscription_checkout('11111111-a1f5-440e-b4cb-68b004693001',
    (select id from public.subscription_plans where months=1),gen_random_uuid());
  perform public.apply_subscription_payment(payment.order_id,payment.amount,'paid','test',payment.id::text,clock_timestamp(),'test');
  perform pg_temp.subscription_assert((select starts_at=now() from public.driver_subscriptions where payment_id=payment.id),'renewal after expiry starts at server time');
end;
$$;
reset role;
select 'subscription database assertions passed' as result;
