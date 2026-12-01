import { createClient } from "npm:@supabase/supabase-js@2.119.2";

import { requestSite } from "../_shared/site.ts";

Deno.serve(async (request) => {
  const { siteUrl, headers } = requestSite(request);

  const reply = (status: number, message: string, result: Record<string, unknown> = {}) =>
    new Response(JSON.stringify({ message, ...result }), { status, headers });

  if (request.method === "OPTIONS") return new Response(null,{status:204,headers});
  if (request.method !== "POST") return reply(405,"Metode tidak diizinkan.");
  let payload;
  try {
    const body = await request.text();
    if (body.length > 4096) return reply(413,"Permintaan terlalu panjang.");
    payload = JSON.parse(body);
  } catch {
    return reply(400,"Permintaan tidak valid.");
  }
  if (!payload || !["email","password","confirmation","fullName","whatsapp"].every(key => typeof payload[key] === "string")) {
    return reply(400,"Lengkapi data pendaftaran.");
  }
  if (!["businessName","businessType","kabupaten","address"].every(k=>typeof payload[k]==="string" && payload[k].trim())) return reply(400,"Lengkapi data usaha.");
  const businessName=payload.businessName.trim(), businessType=payload.businessType.trim(), kabupaten=payload.kabupaten.trim(), address=payload.address.trim();
  if(businessName.length>150 || businessType.length>100 || address.length>500 || !["Badung","Bangli","Buleleng","Denpasar","Gianyar","Jembrana","Karangasem","Klungkung","Tabanan"].includes(kabupaten)) return reply(400,"Data usaha tidak valid.");
  const email = payload.email.trim().toLowerCase();
  const fullName = payload.fullName.trim();
  const whatsapp = payload.whatsapp.trim().replace(/[\s-]/g,"").replace(/^\+62/,"62").replace(/^0/,"62");
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      !fullName || fullName.length > 150 || !/^628[1-9][0-9]{7,10}$/.test(whatsapp)) {
    return reply(400,"Nama, email, atau nomor WhatsApp tidak valid.");
  }
  if (payload.password !== payload.confirmation || payload.password.length < 8 ||
      new TextEncoder().encode(payload.password).length > 72) {
    return reply(400,"Gunakan password 8–72 byte yang sama di kedua kolom.");
  }
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key || !publicKey) return reply(503,"Pendaftaran belum tersedia.");
  const client = createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const source = request.headers.get("x-forwarded-for")?.split(",").pop()?.trim() || "unknown";
  const {data:allowed,error:limitError} = await client.rpc("limit_driver_signup",{
    p_source:source,p_email:email,p_phone:whatsapp
  });
  if (limitError) return reply(503,"Pendaftaran belum tersedia. Coba kembali.");
  if (!allowed) return reply(429,"Terlalu banyak percobaan pendaftaran. Coba lagi nanti.");
  const {error} = await client.auth.admin.createUser({
    email,password:payload.password,email_confirm:false,
    user_metadata:{full_name:fullName,whatsapp}, app_metadata:{bdg_public_partner:{name:businessName,business_type:businessType,kabupaten,address,contact_name:fullName,whatsapp}}
  });
  if (error?.code === "email_exists" || error?.code === "user_already_exists") {
    return reply(409,"Email sudah terdaftar.");
  }
  if (error?.code === "weak_password") return reply(400,"Password belum memenuhi ketentuan keamanan.");
  if (error) return reply(503,"Akun Mitra belum berhasil dibuat.");
  const mailer = createClient(url, publicKey, {auth:{persistSession:false,autoRefreshToken:false}});
  const delivery = await mailer.auth.resend({
    type:"signup", email, options:{emailRedirectTo:siteUrl}
  });
  if (delivery.error) {
    return reply(200,"Akun tersimpan. Email verifikasi belum terkirim. Hubungi pengelola BDG untuk bantuan verifikasi.",{sent:false});
  }
  return reply(200,"Cek email Anda untuk verifikasi. Akun Mitra menunggu persetujuan Owner.",{sent:true});
});
