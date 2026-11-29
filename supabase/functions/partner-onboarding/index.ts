import { createClient } from "npm:@supabase/supabase-js@2.119.2";

const origin = "https://tewesemara.github.io";
const redirectTo = origin + "/bali-driver-guide/?partner-activate=1";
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
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return reply(405, "Metode tidak diizinkan.");
  const bearer = request.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];
  if (!bearer) return reply(401, "Silakan masuk kembali.");

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const publicKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !serviceKey || !publicKey) return reply(503, "Layanan akun belum tersedia.");
  const auth = { persistSession: false, autoRefreshToken: false };
  const service = createClient(url, serviceKey, { auth });
  const { data: identity, error: identityError } = await service.auth.getUser(bearer);
  if (identityError || !identity.user) return reply(401, "Silakan masuk kembali.");

  let payload;
  try {
    const body = await request.text();
    if (body.length > 4096) return reply(413, "Data permintaan terlalu panjang.");
    payload = JSON.parse(body);
  } catch {
    return reply(400, "Permintaan tidak valid.");
  }
  if (!payload || !["create", "existing", "resend", "rotate"].includes(payload.action)) {
    return reply(400, "Permintaan tidak valid.");
  }
  const action = payload.action;
  const passwordSetup = (action === "create" || action === "existing") && payload.setup === "password";
  if (passwordSetup || action === "rotate") {
    if (typeof payload.password !== "string" || payload.password !== payload.confirmation ||
        payload.password.length < 8 || new TextEncoder().encode(payload.password).length > 72) {
      return reply(400,"Gunakan password minimal 8 karakter yang sama di kedua kolom.");
    }
  }
  if (action === "rotate") {
    if (identity.user.app_metadata?.bdg_setup !== "partner_password") return reply(403,"Akses ditolak.");
    if (typeof payload.partnerId !== "string" || !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(payload.partnerId)) {
      return reply(400,"Mitra tidak valid.");
    }
    const sessionClient = createClient(url,publicKey,{
      auth, global:{headers:{Authorization:"Bearer " + bearer}}
    });
    const {data:states,error:stateError} = await sessionClient.rpc("partner_account_states",{p_ids:[payload.partnerId]});
    if (stateError || states?.[0]?.state !== "temporary_password") return reply(403,"Penggantian password awal tidak tersedia.");
    const native = await fetch(url + "/auth/v1/user",{
      method:"PUT", headers:{apikey:publicKey,Authorization:"Bearer " + bearer,"Content-Type":"application/json"},
      body:JSON.stringify({password:payload.password})
    });
    if (!native.ok) {
      const error = await native.json().catch(() => null);
      return reply(400,error?.code === "same_password" || error?.error_code === "same_password"
        ? "Password baru harus berbeda dari password sebelumnya." : "Password belum diperbarui. Periksa ketentuan keamanan dan coba lagi.");
    }
    const activation = await service.rpc("finish_partner_password_setup",{p_user:identity.user.id});
    if (activation.error || !activation.data) return reply(503,"Status penggantian password belum dapat dikonfirmasi.");
    return reply(200,"Password diperbarui. Silakan login kembali.");
  }
  const fields = ["name", "kabupaten", "address", "contact_name", "phone", "email"];
  if (action === "create" && !fields.every((key) => typeof payload.details?.[key] === "string")) {
    return reply(400, "Lengkapi seluruh data Mitra.");
  }
  if (action !== "create" && (typeof payload.partnerId !== "string" || typeof payload.email !== "string" ||
    !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(payload.partnerId))) {
    return reply(400, "Mitra tidak valid.");
  }
  const { data: prepared, error } = await service.rpc("prepare_partner_onboarding", {
    p_actor: identity.user.id,
    p_action: action,
    p_partner_id: action === "create" ? null : payload.partnerId,
    p_details: {
      ...(action === "create" ? Object.fromEntries(fields.map((key) => [key, payload.details[key]])) : {email:payload.email}),
      setup:passwordSetup ? "password" : null,
    },
  });
  if (error || !prepared) {
    const statuses: Record<string, number> = { "42501": 403, "23505": 409, "55P03": 429, P0001: 400 };
    const status = statuses[error?.code || ""] || 503;
    return reply(status, status === 503 ? "Gagal menyiapkan akun. Silakan coba kembali." : error!.message);
  }

  let sent = false;
  let sendLimitReached = false;
  try {
    let userId = prepared.user_id;
    if (action !== "resend") {
      const { data } = await service.auth.admin.createUser({
        email: prepared.email,
        email_confirm: passwordSetup,
        ...(passwordSetup ? {
          password:payload.password,
          app_metadata:{bdg_setup:"partner_password",bdg_email_verification:"unverified"},
        } : {}),
        user_metadata: { bdg_partner_attempt: prepared.attempt },
      });
      userId = data.user?.id;
    }
    if (userId && !passwordSetup) {
      const mailer = createClient(url, publicKey, { auth });
      const result = prepared.confirmed
        ? await mailer.auth.resetPasswordForEmail(prepared.email, { redirectTo })
        : await mailer.auth.signInWithOtp({
          email: prepared.email,
          options: { shouldCreateUser: false, emailRedirectTo: redirectTo },
        });
      sent = !result.error;
      sendLimitReached = result.error?.code === "over_email_send_rate_limit" ||
        result.error?.code === "over_request_rate_limit" || result.error?.status === 429;
    }
  } catch {
    // Reconcile via the reservation even when Auth times out after committing.
  }
  const finished = await service.rpc("finish_partner_onboarding", { p_attempt: prepared.attempt, p_sent: sent });
  if (finished.error || !finished.data) {
    return reply(503, "Hasil belum dapat dikonfirmasi. Muat ulang Data Mitra sebelum mencoba lagi.");
  }
  if (!finished.data.partner_id) {
    return reply(502, "Akun belum berhasil dibuat. Periksa email atau coba kembali.");
  }
  if (passwordSetup) {
    return reply(200,"Akun Admin Mitra tersimpan. Sampaikan password sementara melalui jalur yang aman.",{success:true});
  }
  if (!finished.data.sent && sendLimitReached) {
    return reply(200, "Akun tersimpan. Batas pengiriman email Supabase tercapai. Tunggu hingga kuota tersedia, lalu gunakan Kirim Ulang Email Aktivasi.", { sent: false });
  }
  if (!finished.data.sent) {
    return reply(200, "Akun tersimpan. Email aktivasi gagal dikirim. Gunakan Kirim Ulang Email Aktivasi.", { sent: false });
  }
  return reply(200, "Email aktivasi berhasil dikirim.", { sent: true });
});
