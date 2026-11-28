import { createClient } from "npm:@supabase/supabase-js@2.119.2";

const origin = "https://tewesemara.github.io";
const redirectTo = origin + "/bali-driver-guide/?admin-invite=1";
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
  if (!url || !serviceKey) return reply(503, "Layanan undangan belum tersedia.");
  const client = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: identity, error: identityError } = await client.auth.getUser(bearer);
  if (identityError || !identity.user) return reply(401, "Silakan masuk kembali.");
  const owner = identity.user.id;
  let payload;
  try {
    payload = JSON.parse(await request.text());
  } catch {
    return reply(400, "Permintaan tidak valid.");
  }
  if (!payload || typeof payload.email !== "string" || !["invite", "resend"].includes(payload.action)) {
    return reply(400, "Permintaan tidak valid.");
  }
  const resend = payload.action === "resend";
  const { data: prepared, error } = await client.rpc("prepare_admin_owner_invite", {
    p_owner: owner, p_email: payload.email, p_resend: resend,
    p_name: typeof payload.name === "string" ? payload.name : null,
    p_whatsapp: typeof payload.whatsapp === "string" ? payload.whatsapp : null,
    p_address: typeof payload.address === "string" ? payload.address : null,
  });
  if (error) {
    const message = error.message;
    if (message.startsWith("Hanya Owner")) return reply(403, message);
    if (message.startsWith("Tunggu satu menit")) return reply(429, message);
    if (error.code === "P0001") return reply(400, message);
    return reply(503, "Gagal menyiapkan undangan. Silakan coba kembali.");
  }
  let sent = false;
  let user = prepared.user_id;
  try {
    if (prepared.confirmed) {
      const recovery = await client.auth.resetPasswordForEmail(prepared.email, { redirectTo });
      sent = !recovery.error;
    } else {
      const invitation = await client.auth.admin.inviteUserByEmail(prepared.email, {
        redirectTo, data: { bdg_admin_invitation: prepared.attempt },
      });
      user = invitation.data.user?.id ?? null;
      sent = !invitation.error && !!user;
    }
  } catch {
    sent = false;
  }
  const finish = await client.rpc("finish_admin_owner_invite", {
    p_owner: owner, p_attempt: prepared.attempt, p_user: user, p_sent: sent,
  });
  if (!sent || finish.error || finish.data !== true) {
    return reply(502, "Pengiriman undangan belum berhasil dikonfirmasi. Periksa daftar dan coba kembali jika diperlukan.");
  }
  return reply(200, resend ? "Undangan berhasil dikirim ulang." : "Undangan Admin Owner berhasil dikirim.");
});
