import { createClient } from "npm:@supabase/supabase-js@2.57.0";

const PROJECT_REF = "liokietykricwhdgohsd";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};

function reply(status: number, data: Record<string, unknown>): Response {
  return new Response(JSON.stringify(data), { status, headers: HEADERS });
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { headers: HEADERS });
  if (req.method !== "POST") return reply(405, { error: "Metode tidak didukung." });

  const token = req.headers.get("authorization")?.match(/^Bearer\s+([^\s]+)$/i)?.[1];
  if (!token || token.startsWith("sb_")) {
    return reply(401, { error: "Login Supabase diperlukan." });
  }

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  try {
    if (new URL(url).hostname !== `${PROJECT_REF}.supabase.co`) {
      return reply(503, { error: "Konfigurasi proyek cloud tidak sesuai." });
    }
  } catch (_) {
    return reply(503, { error: "Konfigurasi URL cloud tidak valid." });
  }

  const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
  const secretKey = keys.default || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (typeof secretKey !== "string" || secretKey.length === 0) {
    return reply(503, { error: "Kredensial backend tidak tersedia." });
  }
  const admin = createClient(url, secretKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const raw = await req.text();
    if (raw.length > 2100000) return reply(413, { error: "Payload terlalu besar." });
    const body = JSON.parse(raw || "{}");
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply(400, { error: "Payload harus berupa objek JSON." });
    }
    const organizationId = body.organization_id;
    const operationId = body.operation_id;
    const fields = body.fields;
    const action = body.action;
    if (typeof organizationId !== "string" || !UUID.test(organizationId) ||
        !["create", "update", "add_owner", "add_location", "add_photo", "import_xlsx",
           "migrate_snapshot", "finalize_legacy_photo", "complete_legacy"].includes(action) ||
        (action === "create" && (typeof operationId !== "string" || !UUID.test(operationId))) ||
        (action === "import_xlsx"
            ? (!Array.isArray(fields) || fields.length < 1 || fields.length > 500 ||
               typeof operationId !== "string" || !UUID.test(operationId))
            : (!fields || typeof fields !== "object" || Array.isArray(fields)))) {
      return reply(400, { error: "Organisasi, operation_id, atau data charger tidak valid." });
    }

    if (action !== "migrate_snapshot" && raw.length > 250000) {
      return reply(413, { error: "Request terlalu besar." });
    }
    // Supabase verifies the user token. No actor ID, role, asset code or
    // charger UUID is ever accepted from the request body.
    const { data: identity, error: identityError } = await admin.auth.getUser(token);
    const user = identity.user;
    if (identityError || !user || !user.email_confirmed_at) {
      return reply(401, { error: "Sesi atau email belum terverifikasi." });
    }

    // The atomic database function independently checks the user's *current*
    // membership and that the target is the DCMS Workshop tenant. It alone
    // assigns the UUID, asset number, idempotency ledger and audit event.
    const args = action === "migrate_snapshot"
      ? { p_actor: user.id, p_org: organizationId, p_snapshot: fields }
      : action === "finalize_legacy_photo"
      ? {
          p_actor: user.id, p_org: organizationId,
          p_photo: fields.photo_id, p_storage_path: fields.storage_path,
          p_sha256: fields.sha256,
        }
      : action === "complete_legacy"
      ? { p_actor: user.id, p_org: organizationId }
      : action === "import_xlsx"
      ? {
          p_actor: user.id,
          p_org: organizationId,
          p_operation: operationId,
          p_rows: fields,
        }
      : action === "add_photo"
      ? {
          p_actor: user.id,
          p_org: organizationId,
          p_charger: fields.charger_id,
          p_photo: fields.photo_id,
          p_path: fields.storage_path,
          p_source: fields.source,
          p_sha256: fields.sha256 ?? null,
        }
      : {
          p_action: action,
          p_org: organizationId,
          p_actor: user.id,
          p_payload: fields,
          p_operation: action === "create" ? operationId : null,
        };
    const { data, error } = await admin.rpc(
      action === "migrate_snapshot" ? "dcms_import_legacy_snapshot" :
        action === "finalize_legacy_photo" ? "dcms_finalize_legacy_photo" :
        action === "complete_legacy" ? "dcms_complete_legacy_migration" :
        action === "import_xlsx" ? "dcms_workshop_import_xlsx" :
        action === "add_photo" ? "dcms_attach_charger_photo" : "dcms_workshop_command",
      args,
    );
    if (error) {
      if (error.code === "42501") {
        return reply(403, { error: "Tidak diizinkan mengubah organisasi tersebut." });
      }
      if (error.code === "40001") {
        return reply(409, { error: "Data telah diperbarui pengguna lain. Muat ulang data charger sebelum mengedit." });
      }
      if (error.code === "23505" || error.code === "23514") {
        return reply(409, { error: "Operation ID dipakai untuk request berbeda atau terjadi konflik." });
      }
      if (error.code === "P0002") return reply(404, { error: "Charger tidak ditemukan." });
      if (["22023", "22P02", "22003", "23503"].includes(error.code)) {
        return reply(400, { error: "Data charger tidak valid: periksa spesifikasi." });
      }
      return reply(500, { error: "Registrasi cloud gagal. Gunakan operation ID yang sama untuk mencoba lagi." });
    }
    if (!data || typeof data !== "object" ||
        (action === "import_xlsx"
          ? typeof data.inserted !== "number"
          : ["migrate_snapshot", "complete_legacy"].includes(action)
          ? typeof data.status !== "string"
          : action === "finalize_legacy_photo"
          ? data.ok !== true
          : typeof data.id !== "string")) {
      return reply(500, { error: "Respons perubahan cloud tidak valid." });
    }
    return reply(200, data as Record<string, unknown>);
  } catch (_) {
    return reply(400, { error: "Permintaan JSON tidak dapat diproses." });
  }
});
