import { sandboxFetch, server, uuid, validSignature, verifiedStatus } from "../_shared/midtrans.ts";

Deno.serve(async request => {
  const reply = (status: number) => Response.json({ ok: status === 200 }, { status });
  if (request.method !== "POST") return reply(405);
  const body = await request.json().catch(() => null);
  if (!body) return reply(400);
  const { order_id: order, status_code: code, gross_amount: gross, signature_key: signature } = body;
  if (typeof order !== "string" || !order.startsWith("bdg-s-") || !uuid.test(order.slice(6)) ||
      typeof code !== "string" || !/^\d{3}$/.test(code) ||
      typeof gross !== "string" || !/^\d{1,10}(\.00)?$/.test(gross) ||
      typeof signature !== "string") return reply(400);
  try {
    if (!await validSignature(order, code, gross, signature)) return reply(401);

    const { data: payment, error } = await server.from("subscription_payments")
      .select("id,amount").eq("order_id", order).eq("environment", "sandbox").maybeSingle();
    if (error) return reply(503);
    if (!payment) return reply(404);
    const logRejected = async (result: string) => {
      await server.from("subscription_payment_events").insert({
        payment_id: payment.id, status: "unverified", event_type: "notification",
        verified: false, result,
      });
    };
    if (Number(gross) !== payment.amount) {
      await logRejected("notification_amount_mismatch");
      return reply(422);
    }

    const checked = new Date().toISOString();
    const response = await sandboxFetch("https://api.sandbox.midtrans.com/v2/" + encodeURIComponent(order) + "/status");
    if (!response.ok) {
      await logRejected("status_api_unavailable");
      return reply(503);
    }
    const authority = await response.json();
    const status = verifiedStatus(authority);
    if (authority.order_id !== order || Number(authority.gross_amount) !== payment.amount ||
        typeof authority.transaction_id !== "string" || !authority.transaction_id) {
      await logRejected("status_api_mismatch");
      return reply(422);
    }
    if (!status) {
      await logRejected("unsupported_status");
      return reply(422);
    }
    const { error: applyError } = await server.rpc("apply_subscription_payment", {
      p_order: order, p_amount: payment.amount, p_status: status,
      p_method: authority.payment_type ?? null, p_midtrans_id: authority.transaction_id,
      p_checked: checked, p_event: "notification",
    });
    return reply(applyError ? 503 : 200);
  } catch {
    console.error("Verifikasi notifikasi Sandbox gagal");
    return reply(503);
  }
});
