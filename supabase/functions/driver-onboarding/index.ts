import { createClient } from "npm:@supabase/supabase-js@2.119.2";

const origin = "https://tewesemara.github.io";
const headers = {
  "Access-Control-Allow-Origin": origin,
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const reply = (status: number, message: string, result: Record<string, unknown> = {}) =>
  new Response(JSON.stringify({ message, ...result }), { status, headers });

Deno.serve(async (request) => {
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
  if (!url || !key) return reply(503,"Pendaftaran belum tersedia.");
  const client = createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const source = request.headers.get("x-forwarded-for")?.split(",").pop()?.trim() || "unknown";
  const {data:allowed,error:limitError} = await client.rpc("limit_driver_signup",{
    p_source:source,p_email:email,p_phone:whatsapp
  });
  if (limitError) return reply(503,"Pendaftaran belum tersedia. Coba kembali.");
  if (!allowed) return reply(429,"Terlalu banyak percobaan pendaftaran. Coba lagi nanti.");
  const {error} = await client.auth.admin.createUser({
    email,password:payload.password,email_confirm:true,
    app_metadata:{bdg_email_verification:"unverified"},
    user_metadata:{full_name:fullName,whatsapp}
  });
  if (error?.code === "email_exists" || error?.code === "user_already_exists") {
    return reply(409,"Email sudah terdaftar.");
  }
  if (error?.code === "weak_password") return reply(400,"Password belum memenuhi ketentuan keamanan.");
  if (error) return reply(503,"Akun Driver belum berhasil dibuat.");
  return reply(200,"Pendaftaran berhasil. Silakan login menggunakan email dan password Anda.");
});
