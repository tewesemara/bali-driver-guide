import { projectUrl, sandboxFetch, server, uuid } from "../_shared/midtrans.ts";
import { requestSite } from "../_shared/site.ts";

Deno.serve(async request => {
  const { headers, siteUrl } = requestSite(request);
  const reply = (status: number, data: object) => Response.json(data, { status, headers });
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return reply(405, { error: "Metode tidak didukung." });
  const token = request.headers.get("Authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return reply(401, { error: "Masuk kembali untuk melanjutkan." });
  try {
    const { data: { user }, error: authError } = await server.auth.getUser(token);
    if (authError || !user) return reply(401, { error: "Sesi tidak valid." });
    const body = await request.json().catch(() => null);
    if (!body || typeof body.plan_id !== "string" || typeof body.request_id !== "string" ||
        !uuid.test(body.plan_id) || !uuid.test(body.request_id)) {
      return reply(400, { error: "Permintaan pembayaran tidak valid." });
    }
    const { data: payment, error } = await server.rpc("create_subscription_checkout", {
      p_user: user.id, p_plan: body.plan_id, p_request: body.request_id,
    }).single();
    if (error || !payment) return reply(403, { error: "Sandbox hanya tersedia untuk penguji dengan paket aktif." });
    if (!["creating", "checkout_failed", "pending"].includes(payment.status)) {
      return reply(409, { error: "Transaksi ini sudah diproses. Periksa riwayat pembayaran." });
    }
    if (payment.checkout_url) return reply(200, { checkout_url: payment.checkout_url, order_id: payment.order_id });

    const finish = new URL(siteUrl);
    finish.searchParams.set("bdg_subscription", "sandbox");
    const response = await sandboxFetch("https://app.sandbox.midtrans.com/snap/v1/transactions", {
      method: "POST",
      headers: { "X-Override-Notification": new URL("/functions/v1/subscription-midtrans-webhook", projectUrl).href },
      body: JSON.stringify({
        transaction_details: { order_id: payment.order_id, gross_amount: payment.amount },
        item_details: [{ id: payment.plan_id, price: payment.amount, quantity: 1, name: payment.plan_name.slice(0, 50) }],
        callbacks: { finish: finish.href },
      }),
    });
    if (!response.ok) {
      console.warn("Snap Sandbox", response.status);
      await server.from("subscription_payments").update({ status: "checkout_failed" })
        .eq("id", payment.id).eq("status", "creating");
      return reply(502, { error: "Checkout Sandbox belum dapat dibuka. Coba lagi." });
    }
    const { redirect_url } = await response.json();
    if (typeof redirect_url !== "string" || new URL(redirect_url).origin !== "https://app.sandbox.midtrans.com") {
      throw new Error("invalid_checkout_url");
    }
    const { error: saveError } = await server.from("subscription_payments").update({ checkout_url: redirect_url })
      .eq("id", payment.id);
    if (saveError) throw new Error("checkout_save_failed");
    await server.from("subscription_payments").update({ status: "pending" })
      .eq("id", payment.id).in("status", ["creating", "checkout_failed"]);
    return reply(200, { checkout_url: redirect_url, order_id: payment.order_id });
  } catch {
    console.error("Checkout Sandbox tidak dapat diselesaikan", projectUrl ? "configured" : "unconfigured");
    return reply(502, { error: "Checkout Sandbox belum dapat dibuka. Coba lagi." });
  }
});
