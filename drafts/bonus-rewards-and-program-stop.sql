
alter table public.bdg_bonus_programs
 add column reward_kind text not null default 'cash',
 add column reward_name text,
 add column reward_quantity integer,
 add column reward_description text,
 add column reward_photo text,
 add column stopped_at timestamptz,
 add column stopped_by uuid;
alter table public.bdg_bonus_programs drop constraint bdg_bonus_programs_amount_check,
 add constraint bdg_bonus_programs_reward_check check (
 (reward_kind='cash' and amount>0 and reward_name is null and reward_quantity is null)
 or (reward_kind in ('goods','voucher','mixed') and reward_name is not null and length(trim(reward_name)) between 1 and 160 and reward_quantity is not null and reward_quantity between 1 and 10000 and ((reward_kind='mixed' and amount>0) or (reward_kind in ('goods','voucher') and amount=0)))),
 add constraint bdg_bonus_programs_description_check check (reward_description is null or length(reward_description)<=500),
 add constraint bdg_bonus_programs_photo_check check (reward_photo is null or (length(reward_photo)<=360000 and reward_photo ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$')),
 add constraint bdg_bonus_programs_stop_check check ((stopped_at is null)=(stopped_by is null));
alter policy bonus_program_create on public.bdg_bonus_programs with check (created_by=(select auth.uid()) and stopped_at is null and stopped_by is null and public.is_partner_admin(partner_id) and exists(select 1 from public.partners p where p.id=bdg_bonus_programs.partner_id and p.status='approved' and p.erased_at is null));
alter table public.bdg_bonus_payments drop constraint bdg_bonus_payments_amount_check,
 add column reward_kind text not null default 'cash',
 add column reward_name text,
 add column reward_quantity integer,
 add constraint bdg_bonus_payments_reward_check check (
 (reward_kind='cash' and amount>0 and reward_name is null and reward_quantity is null)
 or (reward_kind in ('goods','voucher','mixed') and reward_name is not null and length(trim(reward_name)) between 1 and 160 and reward_quantity is not null and reward_quantity between 1 and 10000 and ((reward_kind='mixed' and amount>0) or (reward_kind in ('goods','voucher') and amount=0))));
alter table public.bdg_bonus_corrections add column proposed_reward_name text, add column proposed_reward_quantity integer,
 add constraint bdg_bonus_corrections_reward_check check ((proposed_reward_name is null and proposed_reward_quantity is null) or (proposed_reward_name is not null and length(trim(proposed_reward_name)) between 1 and 160 and proposed_reward_quantity is not null and proposed_reward_quantity between 1 and 10000));

CREATE OR REPLACE FUNCTION bdg_private.bonus_correction_request(p_payment uuid, p_amount numeric, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare k uuid; result_id uuid;
begin
select p.partner_id into k from public.bdg_bonus_payments b join public.bdg_bonus_programs p on p.id=b.program_id where b.id=p_payment;
if auth.uid() is null or k is null or not coalesce(public.is_partner_admin(k),false) or not exists(select 1 from public.partners where id=k and status='approved' and erased_at is null) then raise exception 'Akses ditolak'; end if;
if exists(select 1 from public.bdg_bonus_payments where id=p_payment and reward_kind<>'cash') then raise exception 'Gunakan koreksi hadiah'; end if;
if p_amount is null or p_amount<0 or p_amount<>trunc(p_amount) then raise exception 'Nominal tidak valid';end if;
insert into public.bdg_bonus_corrections(payment_id,proposed_amount,reason,requested_by) values(p_payment,p_amount,p_reason,auth.uid()) returning id into result_id;return result_id;
end $function$
;

CREATE OR REPLACE FUNCTION bdg_private.bonus_progress(p_program uuid)
 RETURNS TABLE(driver_id uuid, driver_name text, total_visits bigint, paid_cycles bigint, remaining_visits bigint, next_cycle integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prog public.bdg_bonus_programs%rowtype;
begin
select * into prog from public.bdg_bonus_programs where id=p_program;
if auth.uid() is null or prog.id is null or not coalesce((public.current_role() in ('owner','admin_owner') or public.is_partner_admin(prog.partner_id)),false) then raise exception 'Akses ditolak'; end if;
return query
select d.id,d.name,count(v.id),coalesce(pay.cycles,0),greatest(count(v.id)-coalesce(pay.cycles,0)*prog.target_visits,0),coalesce(pay.cycles,0)::integer+1
from public.visits v join public.drivers d on d.id=v.driver_id
left join lateral (select count(*) cycles from public.bdg_bonus_payments b where b.program_id=prog.id and b.driver_id=d.id) pay on true
where v.partner_id=prog.partner_id and v.created_at>=prog.starts_at and (least(prog.ends_at,prog.stopped_at) is null or v.created_at<least(prog.ends_at,prog.stopped_at)) and d.erased_at is null
group by d.id,d.name,pay.cycles order by d.name;
end $function$
;

CREATE OR REPLACE FUNCTION bdg_private.bonus_report()
 RETURNS TABLE(program_id uuid, program_name text, partner_id uuid, partner_name text, driver_id uuid, driver_name text, target_visits integer, amount numeric, repeatable boolean, total_visits bigint, paid_cycles bigint, remaining_visits bigint)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
select p.id,p.name,p.partner_id,m.name,d.id,d.name,p.target_visits,p.amount,p.repeatable,count(v.id),coalesce(b.n,0),greatest(count(v.id)-coalesce(b.n,0)*p.target_visits,0)
from public.bdg_bonus_programs p join public.partners m on m.id=p.partner_id join public.visits v on v.partner_id=p.partner_id and v.created_at>=p.starts_at and (least(p.ends_at,p.stopped_at) is null or v.created_at<least(p.ends_at,p.stopped_at)) join public.drivers d on d.id=v.driver_id
left join lateral(select count(*) n from public.bdg_bonus_payments x where x.program_id=p.id and x.driver_id=d.id)b on true
where auth.uid() is not null and (public.current_role() in ('owner','admin_owner') or (public.current_role()='driver' and d.user_id=auth.uid() and d.erased_at is null) or (public.current_role()='partner_admin' and public.is_partner_admin(p.partner_id))) group by p.id,m.name,d.id,b.n
$function$
;

CREATE OR REPLACE FUNCTION bdg_private.pay_bonus(p_program uuid, p_driver uuid, p_cycle integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prog public.bdg_bonus_programs%rowtype; ids uuid[]; n integer; result_id uuid;
begin
select * into prog from public.bdg_bonus_programs where id=p_program for update;
if auth.uid() is null or prog.id is null or not coalesce(public.is_partner_admin(prog.partner_id),false) or not exists(select 1 from public.partners where id=prog.partner_id and status='approved' and erased_at is null) then raise exception 'Akses ditolak';end if;
if not exists(select 1 from public.drivers where id=p_driver and erased_at is null) then raise exception 'Driver tidak ditemukan';end if;
select count(*)::integer into n from public.bdg_bonus_payments where program_id=p_program and driver_id=p_driver;
if p_cycle is null or p_cycle<>n+1 then raise exception 'Siklus sudah berubah. Muat ulang data.';end if;
if not prog.repeatable and n>0 then raise exception 'Bonus hanya satu kali';end if;
select array_agg(x.id) into ids from (select v.id from public.visits v where v.partner_id=prog.partner_id and v.driver_id=p_driver and v.created_at>=prog.starts_at and (least(prog.ends_at,prog.stopped_at) is null or v.created_at<least(prog.ends_at,prog.stopped_at)) and not exists(select 1 from public.bdg_bonus_payments b where b.program_id=p_program and b.driver_id=p_driver and v.id=any(b.visit_ids)) order by v.created_at,v.id limit prog.target_visits) x;
if coalesce(cardinality(ids),0)<>prog.target_visits then raise exception 'Target belum tercapai';end if;
insert into public.bdg_bonus_payments(program_id,driver_id,cycle,amount,visit_ids,paid_by,reward_kind,reward_name,reward_quantity) values(p_program,p_driver,p_cycle,prog.amount,ids,auth.uid(),prog.reward_kind,prog.reward_name,prog.reward_quantity) returning id into result_id;
return result_id;
end $function$
;

create function bdg_private.stop_bonus(p_program uuid) returns void language plpgsql security definer set search_path='' as $$
declare p public.bdg_bonus_programs%rowtype;
begin
select * into p from public.bdg_bonus_programs where id=p_program for update;
if auth.uid() is null or p.id is null or not coalesce(public.is_partner_admin(p.partner_id),false) or not exists(select 1 from public.partners where id=p.partner_id and status='approved' and erased_at is null) then raise exception 'Akses ditolak'; end if;
if p.stopped_at is not null or (p.ends_at is not null and p.ends_at<=now()) then raise exception 'Program sudah berakhir'; end if;
update public.bdg_bonus_programs set stopped_at=clock_timestamp(),stopped_by=auth.uid() where id=p_program;
end $$;
create function public.bdg_stop_bonus(p_program uuid) returns void language sql set search_path='' as $$select bdg_private.stop_bonus(p_program)$$;
create function bdg_private.bonus_reward_correction(p_payment uuid,p_amount numeric,p_name text,p_quantity integer,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare b public.bdg_bonus_payments%rowtype; k uuid; result_id uuid;
begin
select * into b from public.bdg_bonus_payments where id=p_payment for update;
select partner_id into k from public.bdg_bonus_programs where id=b.program_id;
if auth.uid() is null or k is null or not coalesce(public.is_partner_admin(k),false) or not exists(select 1 from public.partners where id=k and status='approved' and erased_at is null) then raise exception 'Akses ditolak'; end if;
if b.reward_kind='cash' or p_name is null or length(trim(p_name)) not between 1 and 160 or p_quantity is null or p_quantity not between 1 and 10000 or p_amount is null or p_amount<>trunc(p_amount) or p_amount<0 or (b.reward_kind<>'mixed' and p_amount<>0) then raise exception 'Koreksi tidak valid'; end if;
insert into public.bdg_bonus_corrections(payment_id,proposed_amount,proposed_reward_name,proposed_reward_quantity,reason,requested_by) values(p_payment,p_amount,trim(p_name),p_quantity,p_reason,auth.uid()) returning id into result_id;
return result_id;
end $$;
create function public.bdg_bonus_reward_correction(p_payment uuid,p_amount numeric,p_name text,p_quantity integer,p_reason text) returns uuid language sql set search_path='' as $$select bdg_private.bonus_reward_correction(p_payment,p_amount,p_name,p_quantity,p_reason)$$;
revoke all on function public.bdg_stop_bonus(uuid), public.bdg_bonus_reward_correction(uuid,numeric,text,integer,text),bdg_private.stop_bonus(uuid),bdg_private.bonus_reward_correction(uuid,numeric,text,integer,text) from public,anon;
grant execute on function public.bdg_stop_bonus(uuid),public.bdg_bonus_reward_correction(uuid,numeric,text,integer,text),bdg_private.stop_bonus(uuid),bdg_private.bonus_reward_correction(uuid,numeric,text,integer,text) to authenticated;
