create function public.set_visit_commission_payment(p_visit_id uuid,p_amount numeric,p_no_commission boolean,p_paid boolean) returns void language plpgsql security invoker set search_path='' as $$
declare cid uuid;
begin
 if p_paid is null or (p_paid and p_no_commission) then raise exception 'Status pembayaran tidak valid'; end if;
 perform public.set_visit_commission(p_visit_id,p_amount,p_no_commission);
 if p_paid then
 select id into strict cid from public.commission_records where visit_id=p_visit_id;
 perform public.approve_commission(cid);
 perform public.pay_commission(cid,null);
 end if;
end;$$;
revoke all on function public.set_visit_commission_payment(uuid,numeric,boolean,boolean) from public,anon,authenticated;
grant execute on function public.set_visit_commission_payment(uuid,numeric,boolean,boolean) to authenticated;