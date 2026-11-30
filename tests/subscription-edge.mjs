import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { stripTypeScriptTypes } from "node:module";

const root = new URL("../supabase/functions/", import.meta.url);
const { requestSite } = await import(new URL("_shared/site.ts", root));
const source = async file => stripTypeScriptTypes((await readFile(new URL(file, root), "utf8"))
  .replace(/^(import .*;|export (?=(?:async )?function|const))/gm, ""));
const id = "e323b3dd-ee01-4574-98b9-c88508f37c1f";
const order = "bdg-s-" + id;
const secret = "SB-Mid-server-test-fixture";
let signatureSecret = "sandbox-signature-fixture";
const checkoutUrl = "https://app.sandbox.midtrans.com/snap/v4/redirection/fixture";
const projectUrl = "https://example.test";
let providerStatus = { order_id: order, gross_amount: "20000.00", transaction_id: id, transaction_status: "settlement" };
let applied;
let snapshot;
let fetches = 0;
let availability = 200;
const server = {
  auth: { getUser: async token => ({ data: { user: token === "valid" ? { id } : null } }) },
  rpc: asyncFunction,
  from: () => {
    const builder = {
      select: () => builder, eq: () => builder, in: () => builder, update: () => builder,
      maybeSingle: async () => ({ data: { id, amount: 20000 } }),
      insert: async () => ({}),
    };
    return builder;
  }
};
function asyncFunction(name, params) {
  if (name === "apply_subscription_payment") {
    applied = params;
    return Promise.resolve({});
  }
  snapshot = params;
  return { single: async () => ({ data: { id, order_id: order, plan_id: id, plan_name: "Bulanan", amount: 20000, status: "creating" } }) };
}
const fakeFetch = async (url, options) => {
  fetches++;
  assert.match(url, /^https:\/\/(app|api)\.sandbox\.midtrans\.com\//);
  assert.equal(atob(options.headers.Authorization.slice(6)), secret + ":");
  if (options.method === "POST") {
    assert.equal(options.headers["X-Override-Notification"], projectUrl + "/functions/v1/subscription-midtrans-webhook");
    const data = JSON.parse(options.body);
    assert.deepEqual(data.transaction_details, { order_id: order, gross_amount: 20000 });
    return Response.json({ redirect_url: checkoutUrl }, { status: availability });
  }
  return Response.json(providerStatus);
};
const handlers = {};
const shared = new Function("Deno", "createClient", "fetch",
  await source("_shared/midtrans.ts") + "\nreturn { sandboxFetch, server, uuid, validSignature, verifiedStatus };")(
  { env: { get: key => ({ MIDTRANS_SERVER_KEY_SANDBOX: secret,
    MIDTRANS_SIGNATURE_SECRET_KEY_SANDBOX: signatureSecret, SUPABASE_URL: projectUrl })[key] } },
  () => server, fakeFetch);
for (const slug of ["subscription-checkout", "subscription-midtrans-webhook"]) {
  new Function("Deno", "requestSite", "projectUrl", ...Object.keys(shared), await source(slug + "/index.ts"))(
    { serve: handler => { handlers[slug] = handler; } }, requestSite, projectUrl, ...Object.values(shared));
}
const post = (handler, body, token) => handler(new Request(projectUrl, {
  method: "POST", headers: token ? { Authorization: "Bearer " + token } : {}, body: JSON.stringify(body)
}));
const checkout = handlers["subscription-checkout"];
const request = { plan_id: id, request_id: id, price: 1, driver_id: "other-driver" };
assert.equal((await post(checkout, request, "invalid")).status, 401);
assert.equal((await post(checkout, { ...request, plan_id: "invalid" }, "valid")).status, 400);
assert.equal(fetches, 0);
const success = await post(checkout, request, "valid");
assert.equal(success.status, 200);
assert.equal((await success.json()).checkout_url, checkoutUrl);
assert.deepEqual(snapshot, { p_user: id, p_plan: id, p_request: id });
availability = 503;
assert.equal((await post(checkout, request, "valid")).status, 502);

const webhook = handlers["subscription-midtrans-webhook"];
const event = { order_id: order, status_code: "200", gross_amount: "20000.00", transaction_status: "paid" };
const sign = async (payload, key = signatureSecret) => ({
  ...payload,
  signature_key: Buffer.from(await crypto.subtle.digest("SHA-512",
    new TextEncoder().encode(payload.order_id + payload.status_code + payload.gross_amount + key))).toString("hex")
});
assert.equal((await post(webhook, { ...event, signature_key: "f".repeat(128) })).status, 401);
assert.equal((await post(webhook, await sign(event, secret))).status, 401);
const signedEvent = await sign(event);
const configuredSignatureSecret = signatureSecret;
signatureSecret = "";
assert.equal((await post(webhook, signedEvent)).status, 503);
signatureSecret = configuredSignatureSecret;
assert.equal(applied, undefined);
assert.equal((await post(webhook, await sign({ ...event, gross_amount: "1000.00" }))).status, 422);
assert.equal(applied, undefined);
for (const [status, fraud, expected] of [
  ["settlement", null, "paid"], ["capture", "accept", "paid"], ["capture", "challenge", "challenge"],
  ["capture", "deny", "deny"], ["pending", null, "pending"], ["cancel", null, "cancel"],
  ["expire", null, "expire"], ["deny", null, "deny"], ["failure", null, "failure"],
  ["refund", null, "refund"], ["partial_refund", null, "partial_refund"],
]) {
  providerStatus = { ...providerStatus, transaction_status: status, fraud_status: fraud };
  assert.equal((await post(webhook, await sign(event))).status, 200);
  assert.equal(applied.p_status, expected);
}
providerStatus = { ...providerStatus, gross_amount: "1.00" };
applied = undefined;
assert.equal((await post(webhook, await sign(event))).status, 422);
assert.equal(applied, undefined);
console.log("Sandbox checkout and verified notification assertions passed");
