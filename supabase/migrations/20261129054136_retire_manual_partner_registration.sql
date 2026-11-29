revoke execute on function public.staff_register_partner(text,text,text,text,text,text),
  public.staff_link_partner_admin(uuid,text),bdg_private.staff_link_partner_admin(uuid,text)
  from public,anon,authenticated;
