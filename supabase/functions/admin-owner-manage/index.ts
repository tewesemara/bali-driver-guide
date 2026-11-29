import { createClient } from "npm:@supabase/supabase-js@2.119.2";

const origin = "https://tewesemara.github.io";
const headers = {
  "Access-Control-Allow-Origin": origin,
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const reply = (status: number, message: string) => new Response(JSON.stringify({ message }), { status, headers });

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return reply(405, "Metode tidak diizinkan.");
  const bearer = request.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];
  if (!bearer) return reply(401, "Silakan masuk kembali.");
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return reply(503, "Layanan pengelolaan akun belum tersedia.");
  const client = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: identity, error: identityError } = await client.auth.getUser(bearer);
  if (identityError || !identity.user) return reply(401, "Silakan masuk kembali.");
  let payload;
  try {
    const body = await request.text();
    if (body.length > 4096) return reply(413, "Permintaan terlalu panjang.");
    payload = JSON.parse(body);
  } catch {
    return reply(400, "Permintaan tidak valid.");
  }
  if (!payload || !["edit", "revoke"].includes(payload.action) || typeof payload.id !== "string" ||
      !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(payload.id) ||
      (payload.action === "edit" && !["name","email","whatsapp","address"].every(key => typeof payload[key] === "string"))) {
    return reply(400, "Permintaan tidak valid.");
  }
  const { error } = await client.rpc("manage_admin_owner", {
    p_owner: identity.user.id, p_target: payload.id, p_action: payload.action,
    p_name: payload.name ?? null, p_email: payload.email ?? null,
    p_phone: payload.whatsapp ?? null, p_address: payload.address ?? null,
  });
  if (error) {
    if (error.code === "42501") return reply(403, error.message);
    if (error.code === "23505") return reply(409, "Email sudah terdaftar atau sedang digunakan.");
    if (error.code === "P0001") return reply(400, error.message);
    return reply(503, "Perubahan akun belum dapat disimpan. Coba kembali.");
  }
  if (payload.action === "revoke") {
    // GoTrue soft deletion invalidates the login and sessions while retaining the user ID.
    const { error: authError } = await client.auth.admin.deleteUser(payload.id, true);
    if (authError && authError.status !== 404) {
      return reply(502, "Hak Admin Owner sudah dicabut. Klik Hapus Admin Owner lagi untuk menyelesaikan pencabutan sesi.");
    }
    return reply(200, "Admin Owner berhasil dihapus.");
  }
  return reply(200, "Perubahan profil Admin Owner tersimpan.");
});
