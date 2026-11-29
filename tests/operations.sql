\set ON_ERROR_STOP on
-- Run as postgres in an isolated database with the current schema and migration.
begin;

create function pg_temp.check_result(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'FAILED: %', label; end if;
end;
$$;
create function pg_temp.denied(statement text, expected text) returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'UNEXPECTED SUCCESS: %', statement;
exception when others then
  if position(expected in sqlerrm) = 0 then raise; end if;
end;
$$;
grant execute on function pg_temp.check_result(boolean,text), pg_temp.denied(text,text) to authenticated, anon;

insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000001','owner@example.test','{"full_name":"Owner","whatsapp":"081234500001"}'),
 ('00000000-0000-0000-0000-000000000002','staff@example.test','{"full_name":"Admin Owner","whatsapp":"081234500002"}'),
 ('00000000-0000-0000-0000-000000000003','partner1@example.test','{"full_name":"Admin Mitra A","whatsapp":"081234500003"}'),
 ('00000000-0000-0000-0000-000000000004','partner2@example.test','{"full_name":"Admin Mitra B","whatsapp":"081234500004"}'),
 ('00000000-0000-0000-0000-000000000005','driver@example.test','{"full_name":"Driver","whatsapp":"+62 812-3450-0005"}');
insert into auth.users(id,email,raw_user_meta_data,email_confirmed_at)
values ('00000000-0000-0000-0000-000000000006','other@example.test','{"full_name":"Other","whatsapp":"081234500006"}',now());
select pg_temp.check_result(exists(select 1 from public.drivers where user_id='00000000-0000-0000-0000-000000000006'), 'already-confirmed signup');
update public.profiles set role = case right(id::text, 1)
  when '1' then 'owner' when '2' then 'admin_owner' else 'partner_admin' end
where right(id::text, 1) in ('1','2','3','4');
insert into public.partners(id,name,status) values
 ('10000000-0000-0000-0000-000000000001','Mitra A','approved'),
 ('10000000-0000-0000-0000-000000000002','Mitra B','approved');
insert into public.partner_users(partner_id,user_id,role) values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003','partner_admin'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000004','partner_admin');
insert into public.drivers(id,name,phone,address) values
 ('20000000-0000-0000-0000-000000000005','Driver Impor','081234500005','Alamat lama');
update auth.users set email_confirmed_at = now() where id='00000000-0000-0000-0000-000000000005';
select pg_temp.check_result((select status='pending' from public.driver_claims), 'existing data requires a claim');
select id as claim_id from public.driver_claims \gset

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select pg_temp.check_result((select claimant_email = 'driver@example.test' from public.list_driver_claim_review()), 'staff claim details');
select pg_temp.check_result((select inserted=1 and skipped=1 from public.import_drivers(
  '[{"name":"Duplikat","phone":"+6281234500005"},{"name":"Baru","phone":"081234500007"}]','skip')), 'import skip');
select pg_temp.check_result((select updated=1 from public.import_drivers(
  '[{"name":"Driver Baru","phone":"6281234500005"}]','update')), 'import update');
select pg_temp.check_result((select address='Alamat lama' and user_id is null from public.drivers
  where id='20000000-0000-0000-0000-000000000005'), 'import preserves omitted fields and account link');
select pg_temp.denied($query$select public.import_drivers(
  '[{"name":"Rolled back","phone":"081234500008"},{"name":"","phone":"081234500009"}]','skip')$query$,
  'Nama dan WhatsApp wajib diisi');
select pg_temp.check_result(not exists(select 1 from public.drivers where phone='6281234500008'), 'batch rollback');
select pg_temp.denied($query$select public.owner_assign_admin_owner('00000000-0000-0000-0000-000000000006')$query$, 'Owner');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.check_result((select count(*)=1 from public.partners), 'partner profile RLS');
select pg_temp.check_result((select count(*)=0 from public.list_driver_claim_review()), 'claim review private');
select pg_temp.denied(format('select public.approve_driver_claim(%L)', :'claim_id'), 'izin');
select pg_temp.denied($query$select public.import_drivers('[{"name":"Other","phone":"081234500008"}]','update')$query$, 'Akses ditolak');
select pg_temp.denied($query$select public.search_drivers('10000000-0000-0000-0000-000000000002','Driver')$query$, 'bukan Admin');
select pg_temp.check_result((select count(*)=1 from public.search_drivers('10000000-0000-0000-0000-000000000001','Driver Baru')), 'scoped search');
select pg_temp.denied($query$select public.update_partner_profile('10000000-0000-0000-0000-000000000002','Wrong',null,null,null,null,null)$query$, 'izin');
select pg_temp.denied($query$select * from public.activity_report(2026,'month','10000000-0000-0000-0000-000000000002')$query$, 'Akses ditolak');
select pg_temp.denied($query$select * from public.activity_report(2026,'month')$query$, 'Akses ditolak');
select * from public.record_visit_and_commission('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000005',3,'Asal','Hotel',100000,null) \gset
select public.request_commission_correction(:'commission_id',110000,'Koreksi sebelum pembayaran');
select public.approve_commission(:'commission_id');
select public.pay_commission(:'commission_id',null);
select public.request_commission_correction(:'commission_id',120000,'Koreksi lunas pertama') as correction_id \gset
select pg_temp.check_result((public.list_commission_management()->0->>'linked')::boolean is false, 'unlinked recipient notification data');
select pg_temp.denied(format('select public.request_commission_correction(%L,130000,%L)', :'commission_id','Tumpang tindih'), 'menunggu');
select pg_temp.denied(format('select public.decide_commission_correction(%L,true)', :'correction_id'), 'Akses ditolak');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select pg_temp.check_result((select count(*)=0 from public.visits), 'cross-partner visit RLS');
select pg_temp.check_result((select count(*)=0 from public.commission_records), 'cross-partner commission RLS');
select pg_temp.check_result(jsonb_array_length(public.list_commission_management())=0, 'cross-partner commission RPC');
select pg_temp.denied(format('select public.request_commission_correction(%L,130000,%L)', :'commission_id','Mitra lain'), 'Akses ditolak');
select pg_temp.denied($query$select public.record_visit_and_commission('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000005',3,'Asal','Hotel',100000,null)$query$, 'tidak memiliki akses');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.approve_driver_claim(:'claim_id');
select pg_temp.check_result((select status='approved' from public.list_driver_claim_review()), 'staff approval');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
select pg_temp.denied(format('select public.decide_commission_correction(%L,true)', :'correction_id'), 'Akses ditolak');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',true);
select pg_temp.check_result((select status='approved' from public.driver_claims), 'driver sees own claim');
select pg_temp.check_result(jsonb_array_length(public.list_commission_management())=1, 'linked recipient sees commission');
select public.decide_commission_correction(:'correction_id',true);
select pg_temp.denied(format('select public.decide_commission_correction(%L,true)', :'correction_id'), 'Pengajuan tidak tersedia');
select pg_temp.denied($query$select * from public.activity_report(2026,'month')$query$, 'Akses ditolak');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.request_commission_correction(:'commission_id',110000,'Kembali ke nominal awal') as second_id \gset
select pg_temp.check_result(exists(select 1 from jsonb_array_elements(public.list_commission_management()->0->'corrections') r
    where r->>'id'=:'second_id' and (r->>'old_amount')::numeric=120000), 'successive correction uses effective amount');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',true);
select public.decide_commission_correction(:'second_id',false);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.check_result((select visits=1 and guests=3 and commission=120000 and paid=110000
  from public.activity_report(extract(year from now() at time zone 'Asia/Makassar')::integer,'month','10000000-0000-0000-0000-000000000001')), 'monthly totals preserve payment amount');
select pg_temp.check_result((select count(*)=1 from public.activity_report(extract(year from now() at time zone 'Asia/Makassar')::integer,'day','10000000-0000-0000-0000-000000000001')), 'daily report');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select count(*)=1 from public.activity_report(extract(year from now() at time zone 'Asia/Makassar')::integer,'year')), 'owner yearly report');
select pg_temp.check_result((select amount=110000 and status='paid' from public.commission_records), 'payment remains intact');

-- Partner administration uses verified, dedicated accounts and preserves Owner access.
select pg_temp.denied($query$select public.staff_link_partner_admin('10000000-0000-0000-0000-000000000002','owner@example.test')$query$, 'permission denied');
select public.owner_change_partner_status('10000000-0000-0000-0000-000000000002','suspended');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select pg_temp.denied($query$select public.owner_reactivate_partner('10000000-0000-0000-0000-000000000002')$query$, 'Hanya Owner');
select pg_temp.denied($query$select public.staff_link_partner_admin('10000000-0000-0000-0000-000000000002','other@example.test')$query$, 'permission denied');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.owner_reactivate_partner('10000000-0000-0000-0000-000000000002');
select pg_temp.check_result((select role='owner' from public.profiles where id=auth.uid()), 'Owner role preserved');
reset role;
update public.profiles set role='partner_admin' where id='00000000-0000-0000-0000-000000000006';
insert into public.partner_users(partner_id,user_id,role) values
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000006','partner_admin');
set local role authenticated;
select id as promoted_driver_id from public.drivers where user_id='00000000-0000-0000-0000-000000000006' \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000006',true);
select pg_temp.check_result(public.current_role()='partner_admin' and
  public.is_partner_admin('10000000-0000-0000-0000-000000000002'), 'verified account membership');
select pg_temp.check_result((select count(*)=0 from public.search_drivers('10000000-0000-0000-0000-000000000002','Other')), 'Partner role hidden from Driver search');
select pg_temp.denied(format($query$select public.record_visit_and_commission(
  '10000000-0000-0000-0000-000000000002',%L,3,'Asal','Hotel',100000,null)$query$, :'promoted_driver_id'), 'digunakan untuk mengelola Mitra');

-- Exercise the remaining onboarding and review transitions with dedicated fixtures.
reset role;
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000007','candidate@example.test','{"full_name":"Candidate","whatsapp":"081234500011"}'),
 ('00000000-0000-0000-0000-000000000008','newpartner@example.test','{"full_name":"Mitra Baru","whatsapp":"081234500012"}'),
 ('00000000-0000-0000-0000-000000000009','rejected@example.test','{"full_name":"Ditolak","whatsapp":"081234500013"}');
insert into public.drivers(name,phone) values ('Existing Driver','081234500013');
update auth.users set email_confirmed_at=now()
where id='00000000-0000-0000-0000-000000000009';
select id as reject_id from public.driver_claims
where user_id='00000000-0000-0000-0000-000000000009' \gset
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.denied($query$select public.owner_assign_admin_owner('00000000-0000-0000-0000-000000000007')$query$,'menunggu persetujuan');
select pg_temp.check_result((select role='driver' from public.profiles where id='00000000-0000-0000-0000-000000000007'), 'Driver role preserved until approved role design');
select pg_temp.denied($query$update public.profiles set role='admin_owner' where id='00000000-0000-0000-0000-000000000007'$query$,'permission denied');
select pg_temp.check_result((public.admin_owner_account('  CANDIDATE@EXAMPLE.TEST  ')->>'role')='driver', 'Owner email lookup normalizes spelling');
select pg_temp.check_result(public.admin_owner_account('missing@example.test') is null, 'unknown email result');
select public.assign_partner_admin('00000000-0000-0000-0000-000000000008');
select pg_temp.denied($query$select public.staff_register_partner('Created By Staff',null,null,null,null,null)$query$, 'permission denied');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000008',true);
select public.register_partner('Pendaftaran Mitra') as self_partner_id \gset
select pg_temp.denied($query$select public.register_partner('Pendaftaran Ganda')$query$, 'sudah terhubung');

select pg_temp.check_result(public.is_partner_member(:'self_partner_id'), 'self-registration creates membership');
select public.update_partner_profile(:'self_partner_id','Profil diperbarui',null,null,null,null,null);
select pg_temp.check_result((select name='Profil diperbarui' from public.partners where id=:'self_partner_id'), 'own partner edit');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.approve_partner(:'self_partner_id');
select public.reject_driver_claim(:'reject_id','Verifikasi identitas gagal');
select pg_temp.check_result((select status='rejected' from public.list_driver_claim_review() where id=:'reject_id'), 'staff rejects claim');
select pg_temp.check_result((select count(*)=1 from public.audit_logs where action='reject_driver_claim' and target_id=:'reject_id'), 'claim outcome audited');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000009',true);
select pg_temp.check_result((select notes='Verifikasi identitas gagal' from public.driver_claims), 'Driver sees rejection reason');
select pg_temp.check_result(public.normalize_whatsapp('+62 812-3450-0013')='6281234500013', 'canonical WhatsApp');
select pg_temp.denied($query$select public.normalize_whatsapp('abc081234500013')$query$, 'tidak valid');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.record_partner_visit('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000005',
  '30000000-0000-0000-0000-000000000001',2,'Asal','Hotel',null,null) as visit_pending \gset
select pg_temp.check_result(public.record_partner_visit(
  '10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000005',
  '30000000-0000-0000-0000-000000000001',2,'Asal','Hotel',null,null)=:'visit_pending', 'idempotent visit');
select pg_temp.check_result(not exists(select 1 from public.commission_records where visit_id=:'visit_pending'), 'no nominal creates no commission record');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select pg_temp.denied(format('select public.set_visit_commission(%L,0,false)', :'visit_pending'), 'tidak tersedia');
select pg_temp.check_result(not exists(select 1 from public.partner_visit_rows('10000000-0000-0000-0000-000000000001')), 'partner visit list isolation');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.set_visit_commission(:'visit_pending',0,false);
select pg_temp.check_result((select amount=0 and status='pending' from public.commission_records where visit_id=:'visit_pending'), 'explicit zero is a determined amount');
select public.record_partner_visit('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000005',
  '30000000-0000-0000-0000-000000000002',1,'Asal','Hotel',null,null) as visit_none \gset
select public.set_visit_commission(:'visit_none',null,true);
select pg_temp.check_result((select commission_status='no_commission'
  from public.partner_visit_rows('10000000-0000-0000-0000-000000000001') where id=:'visit_none'), 'no commission is distinct');
select pg_temp.denied(format('select public.set_visit_commission(%L,1,false)', :'visit_none'), 'sudah ditentukan');

select (now() at time zone 'Asia/Makassar')::date as today_wita \gset
select pg_temp.check_result((public.operational_report(:'today_wita',:'today_wita','day',
  '10000000-0000-0000-0000-000000000001')->'series'->0->>'no_commission')::integer=1,
  'report counts explicit no commission separately');
select pg_temp.check_result((public.operational_report(:'today_wita',:'today_wita','day',
  '10000000-0000-0000-0000-000000000001')->'payments'->0->>'correction')::numeric=10000,
  'payment history preserves approved delta');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select pg_temp.denied(format($query$select public.operational_report(%L,%L,'day',
  '10000000-0000-0000-0000-000000000001')$query$, :'today_wita', :'today_wita'), 'Akses ditolak');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',true);
select pg_temp.check_result((select count(*)=3 from public.driver_visit_rows()), 'driver receives own visit history');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000009',true);
select pg_temp.check_result(not exists(select 1 from public.driver_visit_rows()), 'unlinked driver cannot see other visits');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select count(distinct action)=4 from public.audit_logs where target_table='commission_corrections'), 'all correction actions audited');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.denied($query$select public.partner_add_driver('10000000-0000-0000-0000-000000000001',
  'I Wayan Surya','081234500022','Denpasar',null,null,null,null,false)$query$, 'Persetujuan Driver');
select pg_temp.denied($query$select public.partner_add_driver('10000000-0000-0000-0000-000000000001',
  'I Wayan Surya','invalid','Denpasar',null,null,null,null,true)$query$, 'WhatsApp');
select public.partner_add_driver('10000000-0000-0000-0000-000000000001',
  'I Wayan  Surya','+62 812-3450-0022','Denpasar','Alamat privat','Avanza','DK 2 ZZ','SIM privat',true) as intake_driver \gset
select pg_temp.check_result((select bool_and(exists(select 1 from public.search_drivers(
  '10000000-0000-0000-0000-000000000001', sample) r where r.driver_id=:'intake_driver'))
  from unnest(array['I WAYAN SURYA','i wayan surya','I Wayan Surya','wayan sur','Wayan  Surya',
                    '081234500022','6281234500022','+62 812-3450-0022']) sample), 'name and phone search variants');
select public.partner_suggest_driver_correction('10000000-0000-0000-0000-000000000001',:'intake_driver','Periksa plat');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select pg_temp.check_result(exists(select 1 from public.search_drivers(
  '10000000-0000-0000-0000-000000000002','wayan sur') where driver_id=:'intake_driver'), 'shared driver visibility');
select public.record_partner_visit('10000000-0000-0000-0000-000000000002',:'intake_driver',
  '30000000-0000-0000-0000-000000000020',2,'Asal','Hotel',null,null);
select pg_temp.denied($query$select public.partner_add_driver('10000000-0000-0000-0000-000000000002',
  'Nama berbeda','081234500022',null,null,null,null,null,true)$query$, 'sudah terdaftar');
select pg_temp.check_result(not exists(select 1 from public.drivers where id=:'intake_driver'), 'direct partner reads deny private driver fields');
with edited as (update public.drivers set name='Perubahan tidak sah' where id=:'intake_driver' returning id)
select pg_temp.check_result(not exists(select 1 from edited), 'direct update denied');
select pg_temp.denied(format('delete from public.drivers where id=%L', :'intake_driver'), 'permission denied');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((select user_id is null and status='Aktif' and name='I Wayan  Surya'
  from public.drivers where id=:'intake_driver'), 'intake preserves name and creates no account');
select pg_temp.check_result((select count(*)=2 from public.audit_logs where target_id=:'intake_driver'
  and action in ('partner_add_driver','partner_suggest_driver_correction')), 'auditable intake and correction');
select public.owner_change_partner_status('10000000-0000-0000-0000-000000000002','suspended');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004',true);
select pg_temp.denied($query$select public.partner_add_driver('10000000-0000-0000-0000-000000000002',
  'Tidak boleh','081234500023',null,null,null,null,null,true)$query$, 'Mitra belum aktif');
reset role;
insert into auth.users(id,email,raw_user_meta_data,email_confirmed_at)
values ('00000000-0000-0000-0000-000000000011','new-intake@example.test',
  '{"full_name":"I Wayan Surya","whatsapp":"081234500022"}',now());
select pg_temp.check_result((select status='pending' from public.driver_claims
  where user_id='00000000-0000-0000-0000-000000000011' and driver_id=:'intake_driver'), 'self-signup leaves claim pending');
select pg_temp.check_result((select user_id is null from public.drivers where id=:'intake_driver'), 'email confirmation does not link existing Driver');
select id as intake_claim from public.driver_claims
where user_id='00000000-0000-0000-0000-000000000011' and driver_id=:'intake_driver' \gset
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000011',true);
select pg_temp.denied(format('select public.approve_driver_claim(%L)',:'intake_claim'),'izin');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.approve_driver_claim(:'intake_claim');
select pg_temp.check_result((select user_id='00000000-0000-0000-0000-000000000011'
  from public.drivers where id=:'intake_driver'), 'staff-approved intake claim preserves driver id');
reset role;
insert into public.partners(id,name,status) values ('10000000-0000-0000-0000-000000000093','Pending fixture','pending');
insert into public.partner_users(partner_id,user_id,role)
values ('10000000-0000-0000-0000-000000000093','00000000-0000-0000-0000-000000000003','partner_admin');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.denied($query$select public.partner_add_driver('10000000-0000-0000-0000-000000000093',
  'Tidak boleh','081234500023',null,null,null,null,null,true)$query$, 'Mitra belum aktif');


reset role;
insert into public.drivers(id,name,phone,status) values
 ('20000000-0000-0000-0000-000000000085','Fixture Status','081234500085','Menunggu');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.denied($query$update public.drivers set status='Aktif'
  where id='20000000-0000-0000-0000-000000000085'$query$,'Gunakan fungsi');
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Menunggu','Tidak Aktif',null)$query$,'tidak diizinkan');
select pg_temp.check_result(public.change_driver_status('20000000-0000-0000-0000-000000000085','Menunggu','Aktif',null)='Aktif','owner activates pending');
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Menunggu','Aktif',null)$query$,'sudah berubah');
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Aktif','Tidak Aktif',' ')$query$,'wajib diisi');
select public.change_driver_status('20000000-0000-0000-0000-000000000085','Aktif','Tidak Aktif','Dokumen belum lengkap');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Tidak Aktif','Aktif',null)$query$,'Hanya Owner');
select pg_temp.denied($query$update public.drivers set status='Aktif'
  where id='20000000-0000-0000-0000-000000000085'$query$,'Gunakan fungsi');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.check_result((select status='Tidak Aktif' from public.search_drivers(
  '10000000-0000-0000-0000-000000000001','Fixture Status')), 'inactive driver remains visible');
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Tidak Aktif','Aktif',null)$query$,'Hanya Owner');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000005',true);
select pg_temp.denied($query$select public.change_driver_status('20000000-0000-0000-0000-000000000085',
  'Tidak Aktif','Aktif',null)$query$,'Hanya Owner');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.change_driver_status('20000000-0000-0000-0000-000000000085','Tidak Aktif','Aktif',null);
select pg_temp.check_result((select count(*)=3 and bool_or(new_data->>'reason'='Dokumen belum lengkap')
  from public.audit_logs where target_id='20000000-0000-0000-0000-000000000085'), 'all status changes and reason retained');
select public.change_driver_status('20000000-0000-0000-0000-000000000005','Aktif','Tidak Aktif','Istirahat');
select pg_temp.check_result((select user_id='00000000-0000-0000-0000-000000000005'
  from public.drivers where id='20000000-0000-0000-0000-000000000005'), 'driver account retained');
select pg_temp.check_result(exists(select 1 from public.visits where driver_id='20000000-0000-0000-0000-000000000005')
  and exists(select 1 from public.commission_records where driver_id='20000000-0000-0000-0000-000000000005'
    and status='pending'), 'visits and unpaid commission retained');
reset role;
update auth.users set email_confirmed_at=null where id='00000000-0000-0000-0000-000000000005';
update auth.users set email_confirmed_at=now() where id='00000000-0000-0000-0000-000000000005';
select pg_temp.check_result((select status='Tidak Aktif' from public.drivers
  where id='20000000-0000-0000-0000-000000000005'), 'repeat email confirmation preserves inactive status');

reset role;
select public.prepare_admin_owner_invite('00000000-0000-0000-0000-000000000001',
  '  NEW-ADMIN@EXAMPLE.TEST  ','Fixture Admin','081234500087','',false)->>'attempt' as admin_attempt \gset
select pg_temp.denied($query$insert into auth.users(id,email,raw_user_meta_data)
  values('00000000-0000-0000-0000-000000000087','new-admin@example.test','{"whatsapp":"081234500087"}')$query$,'sedang diproses');
insert into auth.users(id,email,raw_user_meta_data)
values('00000000-0000-0000-0000-000000000087','new-admin@example.test',jsonb_build_object('bdg_admin_invitation',:'admin_attempt'));
select pg_temp.check_result(public.finish_admin_owner_invite('00000000-0000-0000-0000-000000000001',
  :'admin_attempt','00000000-0000-0000-0000-000000000087',true), 'delivery recorded');
update auth.users set email_confirmed_at=now() where id='00000000-0000-0000-0000-000000000087';
select pg_temp.check_result((select role='user' from public.profiles where id='00000000-0000-0000-0000-000000000087'),
  'confirmation alone does not grant admin access');
select pg_temp.check_result(not exists(select 1 from public.drivers where user_id='00000000-0000-0000-0000-000000000087'),
  'invitation creates no Driver');
update auth.users set encrypted_password='local-test-marker' where id='00000000-0000-0000-0000-000000000087';
select pg_temp.check_result((select role='admin_owner' from public.profiles where id='00000000-0000-0000-0000-000000000087'),
  'password activation grants role');
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000088','public-role@example.test','{"whatsapp":"081234500088","role":"admin_owner"}');
select pg_temp.check_result((select role='driver' from public.profiles where id='00000000-0000-0000-0000-000000000088'),
  'public metadata cannot assign admin role');
select pg_temp.check_result((select count(*)=2 from public.audit_logs where target_id='00000000-0000-0000-0000-000000000087'
  and action in ('admin_owner_invitation','activate_admin_owner_invitation')), 'invitation and activation audited');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000087',true);
select pg_temp.denied($query$select public.admin_owner_account('owner@example.test')$query$,'Hanya Owner');
select pg_temp.denied($query$select public.prepare_admin_owner_invite(
  '00000000-0000-0000-0000-000000000001','new@example.test','Name','081234500089',null,false)$query$,'permission denied');
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select pg_temp.denied($query$select * from public.activity_report(2026,'month')$query$, 'permission denied');
select pg_temp.denied($query$select * from public.list_driver_claim_review()$query$, 'permission denied');
select pg_temp.denied($query$select * from public.import_drivers('[]','skip')$query$, 'permission denied');
-- Partner onboarding runs without modifying established accounts.
select pg_temp.denied($query$select public.prepare_partner_onboarding(null,'create',null,'{}')$query$, 'permission denied');
reset role;
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000091','spoof-partner@example.test',
  '{"whatsapp":"081234500091","role":"partner_admin","bdg_partner_attempt":"fake"}');
select pg_temp.check_result((select role='driver' from public.profiles
  where id='00000000-0000-0000-0000-000000000091'), 'public partner role spoof blocked');
set local role service_role;
select (public.prepare_partner_onboarding('00000000-0000-0000-0000-000000000002','create',null,
  '{"name":"Objek uji","address":"Alamat uji","kabupaten":"Kota Denpasar","contact_name":"Admin uji","phone":"081234500092","email":"new-partner@example.test"}'
)->>'attempt') as onboarding_attempt \gset
reset role;
insert into auth.users(id,email,raw_user_meta_data,encrypted_password)
values ('00000000-0000-0000-0000-000000000092','new-partner@example.test',
  jsonb_build_object('bdg_partner_attempt',:'onboarding_attempt'),'generated-hash');
select partner_id as onboarded_partner from public.partner_users
  where user_id='00000000-0000-0000-0000-000000000092' \gset
select pg_temp.check_result((select status='pending' from public.partners where id=:'onboarded_partner'), 'new partner starts pending');
set local role service_role;
select (public.finish_partner_onboarding(:'onboarding_attempt',false)->>'sent') as sent_status \gset
reset role;
select pg_temp.check_result(:'sent_status'='false', 'failed email retains linked account');
update auth.users set email_confirmed_at=now() where id='00000000-0000-0000-0000-000000000092';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.approve_partner(:'onboarded_partner');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000092',true);
select pg_temp.check_result((select state='password_required' from public.partner_account_states(array[:'onboarded_partner'::uuid])), 'generated password does not complete activation');
select pg_temp.check_result(not public.is_partner_admin(:'onboarded_partner'), 'approved partner still requires password setup');
reset role;
update auth.users set encrypted_password='chosen-hash' where id='00000000-0000-0000-0000-000000000092';
set local role authenticated;
select pg_temp.check_result(public.is_partner_admin(:'onboarded_partner'), 'approved partner with password can operate');
select pg_temp.check_result(not public.is_partner_admin('10000000-0000-0000-0000-000000000001'), 'partner cannot operate on another site');
reset role;
select pg_temp.check_result((select count(*) = 3 from public.audit_logs where partner_id=:'onboarded_partner'
  and action in ('create_partner_admin','activate_partner_admin','approve_partner')), 'account creation, activation and approval audited');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select pg_temp.denied(format('select public.erase_bdg_account(%L,%L,gen_random_uuid(),%L)', 'partner', :'onboarded_partner','HAPUS'), 'Hanya Owner');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select pg_temp.denied(format('select public.erase_bdg_account(%L,%L,gen_random_uuid(),%L)', 'partner', :'onboarded_partner','HAPUS'), 'Hanya Owner');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.check_result((public.erase_bdg_account('partner','10000000-0000-0000-0000-000000000001',gen_random_uuid())->>'archived')='true',
  'partner with history will be anonymized');
select pg_temp.denied(format('delete from public.partners where id=%L', :'onboarded_partner'), 'permission denied');
select public.erase_bdg_account('partner',:'onboarded_partner','9351687e-b7ea-46e7-9ffa-56638a8902e5','HAPUS');
select pg_temp.check_result((public.erase_bdg_account('partner',:'onboarded_partner',
  '9351687e-b7ea-46e7-9ffa-56638a8902e5','HAPUS')->>'accounts')='1','retry returns the completed operation');
select pg_temp.check_result(not exists(select 1 from public.partners where id=:'onboarded_partner'), 'Owner deletes empty partner');
select pg_temp.check_result(exists(select 1 from public.audit_logs where target_id='9351687e-b7ea-46e7-9ffa-56638a8902e5'
  and action='erase_bdg_account' and actor_id=auth.uid()), 'Owner deletion audited');
reset role;
select pg_temp.check_result(not exists(select 1 from auth.users where id='00000000-0000-0000-0000-000000000092'),
  'deleting partner removes Auth account');
select pg_temp.check_result(not exists(select 1 from bdg_private.partner_onboarding where email='new-partner@example.test'),
  'deleting partner frees email reservation');
insert into auth.users(id,email,raw_user_meta_data)
values ('00000000-0000-0000-0000-000000000098','new-partner@example.test','{"whatsapp":"081234500098"}');
select pg_temp.check_result((select role='driver' from public.profiles where id='00000000-0000-0000-0000-000000000098'),
  'previous partner email reusable as Driver');
set local role anon;
select pg_temp.denied(format('select public.erase_bdg_account(%L,%L,gen_random_uuid(),%L)', 'partner', :'onboarded_partner','HAPUS'), 'permission denied');
reset role;
set local role service_role;
select pg_temp.denied($query$select public.manage_admin_owner('00000000-0000-0000-0000-000000000087',
  '00000000-0000-0000-0000-000000000001','revoke',null,null,null,null)$query$,'Hanya Owner');
select pg_temp.denied($query$select public.manage_admin_owner('00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001','revoke',null,null,null,null)$query$,'Target');
select pg_temp.denied($query$select public.manage_admin_owner('00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000087','edit','Nama Baru','driver@example.test','081234500087','Alamat')$query$,'Email sudah terdaftar');
select public.manage_admin_owner('00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000087','edit','Nama Baru','verified-admin@example.test','081234500087','Alamat Baru');
reset role;
select pg_temp.check_result((select full_name='Nama Baru' and role='admin_owner' and whatsapp='6281234500087'
  from public.profiles where id='00000000-0000-0000-0000-000000000087'), 'edit preserves Admin Owner role');
select pg_temp.check_result((select email<>'verified-admin@example.test' and raw_user_meta_data->>'address'='Alamat Baru'
  from auth.users where id='00000000-0000-0000-0000-000000000087'), 'unverified email stays unchanged');
update auth.users set email='verified-admin@example.test' where id='00000000-0000-0000-0000-000000000087';
select pg_temp.check_result((select email='verified-admin@example.test'
  from public.profiles where id='00000000-0000-0000-0000-000000000087'), 'verified email syncs');
set local role service_role;
select public.manage_admin_owner('00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000087','revoke',null,null,null,null);
reset role;
select pg_temp.check_result(not exists(select 1 from bdg_private.admin_owner_invites
  where user_id='00000000-0000-0000-0000-000000000087'), 'revocation cancels invitation');
select pg_temp.check_result((select count(*)=3 from public.audit_logs where target_id='00000000-0000-0000-0000-000000000087'
  and action in ('edit_admin_owner','verify_admin_owner_email','revoke_admin_owner')), 'edit and revocation audit');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000087',true);
select pg_temp.check_result(public.current_role()='user', 'old token loses administrative access');
select pg_temp.denied($query$select public.manage_admin_owner(null,null,'revoke',null,null,null,null)$query$,'permission denied');
reset role;
set local role service_role;
select pg_temp.check_result(public.limit_driver_signup('fixture','limit@example.test','6281234599999'), 'first signup allowed');
select pg_temp.check_result(public.limit_driver_signup('fixture','limit@example.test','6281234599999'), 'second signup allowed');
select pg_temp.check_result(public.limit_driver_signup('fixture','limit@example.test','6281234599999'), 'third signup allowed');
select pg_temp.check_result(public.limit_driver_signup('fixture','limit@example.test','6281234599999'), 'fourth signup allowed');
select pg_temp.check_result(not public.limit_driver_signup('fixture','limit@example.test','6281234599999'), 'repeated signup limited');
select (public.prepare_partner_onboarding('00000000-0000-0000-0000-000000000002','create',null,
  '{"name":"Mitra sandi","address":"Alamat uji","kabupaten":"Kota Denpasar","contact_name":"Penguji","phone":"081234500096","email":"partner-password@example.test","setup":"password"}'
)->>'attempt') as password_attempt \gset
reset role;
insert into auth.users(id,email,raw_user_meta_data,raw_app_meta_data,encrypted_password,email_confirmed_at)
values ('00000000-0000-0000-0000-000000000096','partner-password@example.test',
  jsonb_build_object('bdg_partner_attempt',:'password_attempt'),
  '{"bdg_email_verification":"unverified"}','temporary-synthetic-hash',now());
select partner_id as setup_partner from public.partner_users where user_id='00000000-0000-0000-0000-000000000096' \gset
select public.finish_partner_onboarding(:'password_attempt',false);
select pg_temp.check_result((select delivery='not_required' from bdg_private.partner_onboarding
  where partner_id=:'setup_partner'), 'no email recorded for password onboarding');
update auth.users set encrypted_password='synthetic-direct-change' where id='00000000-0000-0000-0000-000000000096';
select pg_temp.check_result((select activated_at is null from bdg_private.partner_onboarding
  where partner_id=:'setup_partner'), 'native password update does not bypass setup');
select pg_temp.denied($query$update auth.users set recovery_token='synthetic-token'
  where id='00000000-0000-0000-0000-000000000096'$query$, 'belum diverifikasi');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000096',true);
select pg_temp.denied($query$select public.finish_partner_password_setup('00000000-0000-0000-0000-000000000096')$query$,'permission denied');
reset role;
insert into public.drivers(id,name,phone) values
  ('10000000-0000-0000-0000-000000000098','Driver tanpa login','081234500099');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select pg_temp.denied($query$select public.erase_bdg_account('admin_owner','00000000-0000-0000-0000-000000000001',gen_random_uuid(),'HAPUS')$query$,'Owner');
select public.erase_bdg_account('driver','10000000-0000-0000-0000-000000000098',gen_random_uuid(),'HAPUS');
select public.erase_bdg_account('admin_owner','00000000-0000-0000-0000-000000000087',gen_random_uuid(),'HAPUS');
reset role;
select pg_temp.check_result(not exists(select 1 from public.drivers where id='10000000-0000-0000-0000-000000000098'),
  'unlinked driver removed');
select pg_temp.check_result(not exists(select 1 from auth.users where id='00000000-0000-0000-0000-000000000087'),
  'Admin Owner is physically removed');
select pg_temp.check_result(not exists(select 1 from public.audit_logs where target_id='00000000-0000-0000-0000-000000000087'
  and (old_data is not null or new_data is not null)), 'Admin Owner audit payload scrubbed');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select (public.operational_report('2025-01-01','2028-01-01','year',null)->'series')::text as original_totals \gset
select public.erase_bdg_account('driver',:'intake_driver',gen_random_uuid(),'HAPUS');
select pg_temp.check_result((select name='Driver Terhapus' and phone is null and license_no is null and erased_at is not null
  from public.drivers where id=:'intake_driver'), 'Driver business history has only anonymous identity');
select pg_temp.check_result(exists(select 1 from public.visits where driver_id=:'intake_driver'), 'anonymized driver visit retained');
select pg_temp.denied($query$select public.erase_bdg_account('partner','10000000-0000-0000-0000-000000000001',gen_random_uuid(),'HAPUS')$query$,'akses pengguna lain');
reset role;
delete from public.partner_users where partner_id='10000000-0000-0000-0000-000000000093'
  and user_id='00000000-0000-0000-0000-000000000003';
set local role authenticated;
select public.erase_bdg_account('partner','10000000-0000-0000-0000-000000000001',gen_random_uuid(),'HAPUS');
select pg_temp.check_result((select name='Mitra Terhapus' and email is null and erased_at is not null
  from public.partners where id='10000000-0000-0000-0000-000000000001'), 'Mitra identity scrubbed');
select pg_temp.check_result(exists(select 1 from public.commission_records
  where partner_id='10000000-0000-0000-0000-000000000001'), 'anonymous Mitra commission retained');
select pg_temp.check_result((public.operational_report('2025-01-01','2028-01-01','year',null)->'series')=:'original_totals'::jsonb,
  'financial totals unchanged after anonymization');
rollback;
