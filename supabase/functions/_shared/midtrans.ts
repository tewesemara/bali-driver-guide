import { createClient } from "npm:@supabase/supabase-js@2.89.0";

export const projectUrl = Deno.env.get("SUPABASE_URL")!;
export const server = createClient(projectUrl, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});
export const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function sandboxKey() {
  const key = Deno.env.get("MIDTRANS_SERVER_KEY_SANDBOX")?.trim();
  if (!key?.startsWith("SB-Mid-server-")) throw new Error("sandbox_unavailable");
  return key;
}

export async function sandboxFetch(path: string, options: RequestInit = {}) {
  return await fetch(path, {
    ...options, redirect: "error", signal: AbortSignal.timeout(12000),
    headers: {
      ...options.headers,
      "Authorization": "Basic " + btoa(sandboxKey() + ":"),
      "Content-Type": "application/json", "Accept": "application/json",
    },
  });
}

export async function validSignature(order: string, code: string, amount: string, signature: string) {
  if (!/^[a-f\d]{128}$/i.test(signature)) return false;
  const signatureSecret = Deno.env.get("MIDTRANS_SIGNATURE_SECRET_KEY_SANDBOX")?.trim();
  if (!signatureSecret) throw new Error("sandbox_signature_secret_unavailable");
  const bytes = await crypto.subtle.digest("SHA-512", new TextEncoder().encode(order + code + amount + signatureSecret));
  const expected = Array.from(new Uint8Array(bytes), x => x.toString(16).padStart(2, "0")).join("");
  return expected === signature.toLowerCase();
}

export function verifiedStatus(transaction: Record<string, unknown>): string | undefined {
  switch (transaction.transaction_status) {
    case "settlement": return "paid";
    case "capture":
      if (transaction.fraud_status === "accept") return "paid";
      if (transaction.fraud_status === "challenge") return "challenge";
      if (transaction.fraud_status === "deny") return "deny";
      return undefined;
    case "pending": case "deny": case "cancel": case "expire":
    case "refund": case "partial_refund": case "failure": return transaction.transaction_status;
    default: return undefined;
  }
}
