import { createClient } from "npm:@supabase/supabase-js@2.57.0";

// Read-only audit display endpoint. Authentication and Workshop membership
// are checked before service credentials can read any event/profile.
const PROJECT_REF = "liokietykricwhdgohsd";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};

function reply(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: HEADERS });
}

function nonEmptyName(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const text = value.trim();
  return text.length > 0 ? text : null;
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
    if (new URL(url).hostname !== PROJECT_REF + ".supabase.co") {
      return reply(503, { error: "Konfigurasi DCMS tidak valid." });
    }
  } catch (_) {
    return reply(503, { error: "Konfigurasi cloud tidak valid." });
  }

  let secretKey: string;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}");
    secretKey = keys.default || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  } catch (_) {
    return reply(503, { error: "Konfigurasi backend tidak valid." });
  }
  if (!secretKey) {
    return reply(503, { error: "Kredensial backend tidak tersedia." });
  }

  const admin = createClient(url, secretKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const raw = await req.text();
    if (raw.length > 2048) return reply(413, { error: "Request terlalu besar." });
    const body = JSON.parse(raw || "{}");
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply(400, { error: "Payload tidak valid." });
    }
    const orgId = body.organization_id;
    const chargerId = body.charger_id;
    if (typeof orgId !== "string" || !UUID.test(orgId) ||
        typeof chargerId !== "string" || !UUID.test(chargerId)) {
      return reply(400, { error: "Organisasi atau charger tidak valid." });
    }

    const { data: auth, error: authError } = await admin.auth.getUser(token);
    if (authError || !auth.user || !auth.user.email_confirmed_at) {
      return reply(401, { error: "Sesi atau email belum terverifikasi." });
    }
    const [{ data: membership, error: memberError },
           { data: org, error: orgError }] = await Promise.all([
      admin.from("organization_members")
        .select("is_active")
        .eq("organization_id", orgId)
        .eq("user_id", auth.user.id)
        .eq("is_active", true)
        .maybeSingle(),
      admin.from("organizations")
        .select("name")
        .eq("id", orgId)
        .maybeSingle(),
    ]);
    if (memberError || orgError) {
      return reply(500, { error: "Pemeriksaan akses audit gagal." });
    }
    if (!membership || org?.name !== "DCMS Workshop") {
      return reply(403, { error: "Akses riwayat workshop ditolak." });
    }

    const { data: charger, error: chargerError } = await admin
      .from("chargers")
      .select("id")
      .eq("organization_id", orgId)
      .eq("id", chargerId)
      .maybeSingle();
    if (chargerError) return reply(500, { error: "Pemeriksaan charger gagal." });
    if (!charger) return reply(404, { error: "Charger tidak ditemukan." });

    const { data: events, error: eventsError } = await admin
      .from("charger_events")
      .select("event_type,occurred_at,details,actor_user_id,legacy_operator_name")
      .eq("organization_id", orgId)
      .eq("charger_id", chargerId)
      .order("occurred_at", { ascending: false })
      .order("id", { ascending: false })
      .limit(200);
    if (eventsError) return reply(500, { error: "Gagal memuat riwayat charger." });

    const actorIds = [...new Set((events ?? [])
      .map((event) => event.actor_user_id)
      .filter((id): id is string => typeof id === "string" && UUID.test(id)))];
    const { data: profiles, error: profilesError } = actorIds.length
      ? await admin.from("profiles").select("id,display_name").in("id", actorIds)
      : { data: [], error: null };
    if (profilesError) return reply(500, { error: "Gagal memuat nama operator." });

    const names = new Map<string, string | null>((profiles ?? []).map((p) =>
      [p.id as string, nonEmptyName(p.display_name)] as const));
    const history = (events ?? []).map((event) => {
      const actor = event.actor_user_id;
      const name = nonEmptyName(event.legacy_operator_name) ??
        (typeof actor === "string"
          ? names.get(actor) ?? "Nama operator belum diatur"
          : "Operator tidak tercatat");
      return {
        event_type: event.event_type,
        occurred_at: event.occurred_at,
        details: event.details,
        operator_name: name,
      };
    });
    return reply(200, { events: history });
  } catch (_) {
    return reply(400, { error: "Permintaan riwayat tidak dapat diproses." });
  }
});
