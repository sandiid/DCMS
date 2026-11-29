import { createClient } from "npm:@supabase/supabase-js@2.57.0";

const PROJECT = "liokietykricwhdgohsd";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ACTIONS = new Set([
  "inspect", "set_readiness", "repair_open", "repair_status",
  "component_add", "stock_receive", "shortage_report", "shortage_resolve",
  "transfer", "purchase_request", "purchase_status",
]);
const headers = {
  "content-type": "application/json; charset=utf-8",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "access-control-allow-methods": "OPTIONS, POST",
  "cache-control": "no-store",
};
function reply(status: number, data: Record<string, unknown>): Response {
  return new Response(JSON.stringify(data), { status, headers });
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") return new Response(null, { headers });
  if (request.method !== "POST") return reply(405, { error: "Metode tidak didukung." });

  const token = request.headers.get("authorization")?.match(/^Bearer\s+([^\s]+)$/i)?.[1];
  if (!token || token.startsWith("sb_")) {
    return reply(401, { error: "Login Supabase diperlukan." });
  }

  let body: Record<string, unknown>;
  try {
    const raw = await request.text();
    if (raw.length > 10000) return reply(413, { error: "Permintaan terlalu besar." });
    const value = JSON.parse(raw);
    if (!value || typeof value !== "object" || Array.isArray(value)) {
      return reply(400, { error: "JSON harus berupa objek." });
    }
    body = value;
  } catch {
    return reply(400, { error: "JSON tidak valid." });
  }

  const organizationId = body.organization_id;
  const operationId = body.operation_id;
  const action = body.action;
  const payload = body.fields;
  if (typeof organizationId !== "string" || !UUID.test(organizationId) ||
      typeof operationId !== "string" || !UUID.test(operationId) ||
      typeof action !== "string" || !ACTIONS.has(action) ||
      !payload || typeof payload !== "object" || Array.isArray(payload)) {
    return reply(400, { error: "Organisasi, aksi, atau operation ID tidak valid." });
  }

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  let valid = false;
  try {
    valid = new URL(url).hostname === `${PROJECT}.supabase.co`;
  } catch { /* invalid configuration */ }
  if (!valid) return reply(503, { error: "Proyek Supabase backend tidak sesuai." });

  const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
  const key = keys.default || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (typeof key !== "string" || !key) {
    return reply(503, { error: "Kredensial backend belum tersedia." });
  }
  const admin = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: identity, error: authError } = await admin.auth.getUser(token);
  if (authError || !identity.user || !identity.user.email_confirmed_at) {
    return reply(401, { error: "Sesi atau email belum terverifikasi." });
  }

  // The PostgreSQL SECURITY INVOKER RPC is service-role-only. It checks
  // active membership, requested organization, workflow role, and stock
  // invariants atomically; the caller never supplies its actor identity.
  const { data, error } = await admin.rpc("dcms_workflow_command", {
    p_actor: identity.user.id,
    p_org: organizationId,
    p_action: action,
    p_payload: payload,
    p_operation: operationId,
  });
  if (error) {
    if (error.code === "42501") {
      return reply(403, { error: "Role/keanggotaan tidak mengizinkan tindakan tersebut." });
    }
    if (error.code === "P0002") return reply(404, { error: "Data tidak ditemukan." });
    if (["23505", "23514", "23503", "23502", "23513"].includes(error.code)) {
      return reply(409, { error: error.message });
    }
    if (["22023", "22P02", "22003", "23508", "23509", "23510", "23511", "23512"].includes(error.code)) {
      return reply(400, { error: "Data isian tidak sesuai ketentuan." });
    }
    return reply(500, { error: "Perubahan belum dikonfirmasi server. Coba lagi memakai operation ID sama." });
  }
  if (!data || typeof data !== "object") {
    return reply(502, { error: "Respons server tidak valid." });
  }
  return reply(200, data as Record<string, unknown>);
});
