import { createClient } from "npm:@supabase/supabase-js@2.119.2";

Deno.serve(async request => {
  if (request.method !== "POST") return new Response(null, { status: 405 });

  const token = request.headers.get("authorization")?.match(/^Bearer ([a-f0-9]{64})$/)?.[1];
  if (!token) return new Response(null, { status: 401 });

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return new Response(null, { status: 503 });

  const db = createClient(url, serviceKey, { auth: { persistSession: false } });
  const { data: authorized, error: authError } = await db.rpc("authorize_driver_identity_cleanup", {
    p_token: token,
  });
  if (authError) return new Response(null, { status: 502 });
  if (authorized !== true) return new Response(null, { status: 401 });

  const { data, error } = await db.rpc("list_driver_identity_cleanup");
  if (error || !Array.isArray(data)) return new Response(null, { status: 502 });

  const paths: string[] = data.map(row => row.object_path);
  if (!paths.length) return Response.json({ processed: 0 });

  const { error: removalError } = await db.storage.from("bdg-driver-identity").remove(paths);
  if (removalError) return new Response(null, { status: 502 });

  const { error: finalizationError } = await db.rpc("finish_driver_identity_cleanup", { p_paths: paths });
  if (finalizationError) return new Response(null, { status: 502 });

  return Response.json({ processed: paths.length });
});
