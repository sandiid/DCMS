import { createClient } from "npm:@supabase/supabase-js@2.57.0";

type Role = "technician" | "supervisor" | "admin";
type Payload = Record<string, unknown>;

const PROJECT_REF = "liokietykricwhdgohsd";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const ROLES = new Set<Role>(["technician", "supervisor", "admin"]);
const headers = {
  "content-type": "application/json; charset=utf-8",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, apikey, content-type, x-client-info",
  "access-control-allow-methods": "POST, OPTIONS",
  "cache-control": "no-store",
};

function respond(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers });
}
function inputString(v: unknown): string {
  return typeof v === "string" ? v.trim() : "";
}
function validRole(v: unknown): v is Role {
  return typeof v === "string" && ROLES.has(v as Role);
}
function userError(message: string, code = 400): Response {
  return respond(code, { error: message });
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "POST") return userError("Metode tidak diperbolehkan.", 405);

  const authHeader = req.headers.get("authorization") ?? "";
  const token = authHeader.match(/^Bearer\s+([^\s]+)$/i)?.[1];
  if (!token || token.startsWith("sb_")) {
    return userError("Silakan login dengan akun Supabase Auth.", 401);
  }

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  if (new URL(url).hostname !== `${PROJECT_REF}.supabase.co`) {
    return userError("Konfigurasi backend belum benar.", 503);
  }

  // Privileged key stays in the Edge Function runtime, never the Flutter app.
  const secrets = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}");
  const secretKey = secrets.default || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (typeof secretKey !== "string" || !secretKey) {
    return userError("Kredensial server belum tersedia.", 503);
  }
  const admin = createClient(url, secretKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  try {
    const text = await req.text();
    if (text.length > 8192) return userError("Ukuran permintaan terlalu besar.", 413);
    const body: Payload = JSON.parse(text || "{}");
    const organizationId = inputString(body.organization_id);
    const action = inputString(body.action);
    if (!UUID.test(organizationId)) return userError("Organisasi tidak valid.");
    if (!["list", "invite", "set_role", "set_active"].includes(action)) {
      return userError("Aksi tidak dikenal.");
    }

    // Always validate the token with Supabase Auth, not client-supplied user IDs
    // or mutable user_metadata. Verify admin role freshly on EVERY request.
    const { data: auth, error: authError } = await admin.auth.getUser(token);
    const caller = auth.user;
    if (authError || !caller || !caller.email_confirmed_at) {
      return userError("Akun harus login dan emailnya terverifikasi.", 401);
    }
    const { data: permission, error: permissionError } = await admin
      .from("organization_members")
      .select("role,is_active")
      .eq("organization_id", organizationId)
      .eq("user_id", caller.id)
      .maybeSingle();
    if (permissionError) return userError("Pemeriksaan akses gagal.", 500);
    if (!permission || permission.role !== "admin" || !permission.is_active) {
      return userError("Hanya Admin aktif organisasi yang dapat mengelola operator.", 403);
    }

    if (action === "list") {
      const { data: rows, error } = await admin
        .from("organization_members")
        .select("user_id,role,is_active,created_at")
        .eq("organization_id", organizationId)
        .order("created_at", { ascending: true })
        .limit(100);
      if (error) return userError("Gagal membaca daftar operator.", 500);
      const members = rows || [];
      const ids = members.map((m) => m.user_id);
      const { data: profiles, error: profileError } = ids.length === 0
        ? { data: [], error: null }
        : await admin.from("profiles").select("id,display_name").in("id", ids);
      if (profileError) return userError("Gagal membaca profil operator.", 500);
      const names = new Map((profiles ?? []).map((p) => [p.id, p.display_name]));
      // Auth email addresses remain privileged; return only to an active Admin
      // of this organization. No other organizations' members are enumerated.
      const enriched = await Promise.all(members.map(async (m) => {
        const { data: authUser } = await admin.auth.admin.getUserById(m.user_id);
        return {
          user_id: m.user_id,
          display_name: names.get(m.user_id) ?? "Operator",
          email: authUser?.user?.email ?? null,
          role: m.role,
          is_active: m.is_active,
          created_at: m.created_at,
        };
      }));
      return respond(200, { members: enriched, count: enriched.length });
    }

    if (action === "invite") {
      const email = inputString(body.email).toLowerCase();
      const displayName = inputString(body.display_name);
      const role = body.role;
      if (!EMAIL.test(email) || email.length > 254 ||
          displayName.length < 2 || displayName.length > 100 ||
          !validRole(role) || role === "admin") {
        return userError("Email, nama (2–100 karakter), atau role undangan tidak valid.");
      }

      const { count, error: countError } = await admin
        .from("organization_members")
        .select("user_id", { count: "exact", head: true })
        .eq("organization_id", organizationId);
      if (countError) return userError("Tidak dapat memeriksa batas operator.", 500);
      if ((count ?? 0) >= 100) {
        return userError("Batas pilot 100 operator per organisasi tercapai.", 409);
      }

      let id: string | undefined;
      let invitationSent = false;
      const { data: invited, error: invitationError } =
        await admin.auth.admin.inviteUserByEmail(email, {
          data: { display_name: displayName },
        });
      if (invitationError) {
        // Never treat SMTP failures or unauthorized email destinations as an
        // existing account. In particular, Supabase's default SMTP only
        // delivers to authorized team addresses.
        const errorCode = String(invitationError.code ?? "");
        const exists = errorCode === "email_exists" ||
          errorCode === "user_already_exists" ||
          /already (been )?registered|already exists/i.test(invitationError.message);
        if (!exists) {
          return userError(
            "Undangan gagal: periksa SMTP khusus, izin alamat tujuan, dan limit email Supabase.",
            502,
          );
        }
        // Existing Auth identity may safely join this workshop with the
        // current Admin's explicit authorization, without re-sending mail.
        let found;
        for (let page = 1; page <= 10; page++) {
          const { data, error } = await admin.auth.admin.listUsers({
            page, perPage: 1000,
          });
          if (error) return userError("Gagal memeriksa pengguna Auth.", 500);
          found = data.users.find((u) => u.email?.toLowerCase() === email);
          if (found || data.users.length < 1000) break;
        }
        if (!found) {
          // Do not surface internal Auth errors or email provider details.
          return userError("Undangan gagal. Periksa SMTP, limit email, atau alamat yang digunakan.", 502);
        }
        id = found.id;
      } else {
        id = invited.user?.id;
        invitationSent = true;
      }
      if (!id || !UUID.test(id)) return userError("Identitas undangan tidak valid.", 502);

      const { error: existingError, data: existing } = await admin
        .from("organization_members")
        .select("user_id")
        .eq("organization_id", organizationId)
        .eq("user_id", id)
        .maybeSingle();
      if (existingError) return userError("Gagal mengecek keanggotaan.", 500);
      if (existing) return userError("Akun sudah menjadi anggota organisasi.", 409);

      const { error: profileError } = await admin.from("profiles")
        .upsert({ id, display_name: displayName }, {
          onConflict: "id",
          ignoreDuplicates: true,
        });
      if (profileError) return userError("Profil tidak berhasil disiapkan.", 500);
      // Trigger writes the audit event atomically alongside membership.
      const { error: addError } = await admin.from("organization_members").insert({
        organization_id: organizationId,
        user_id: id,
        role,
        is_active: true,
        updated_by: caller.id,
      });
      if (addError) {
        if (addError.code === "23505") return userError("Operator sudah terdaftar.", 409);
        return userError("Keanggotaan belum berhasil disimpan. Coba undang kembali.", 500);
      }
      return respond(200, {
        ok: true, invitation_sent: invitationSent,
        message: invitationSent
          ? "Undangan terkirim. Operator dapat aktivasi dari email."
          : "Akun Auth yang sudah ada berhasil ditambahkan ke workshop.",
      });
    }

    const targetId = inputString(body.user_id);
    if (!UUID.test(targetId)) return userError("User ID tidak valid.");
    if (targetId === caller.id) {
      return userError("Admin tidak dapat mengubah role/status akun sendiri.", 403);
    }
    const { data: target, error: targetError } = await admin
      .from("organization_members")
      .select("role,is_active")
      .eq("organization_id", organizationId)
      .eq("user_id", targetId)
      .maybeSingle();
    if (targetError) return userError("Gagal memeriksa operator.", 500);
    if (!target) return userError("Operator tidak terdaftar di workshop ini.", 404);

    if (action === "set_role") {
      if (!validRole(body.role)) return userError("Role tidak valid.");
      if (target.role === body.role) return respond(200, { ok: true, unchanged: true });
      const { error } = await admin.from("organization_members")
        .update({ role: body.role, updated_by: caller.id })
        .eq("organization_id", organizationId)
        .eq("user_id", targetId);
      if (error) return userError("Perubahan role ditolak. Pastikan tetap ada Admin aktif.", 409);
      return respond(200, { ok: true });
    }

    if (typeof body.is_active !== "boolean") return userError("Status tidak valid.");
    if (target.is_active === body.is_active) {
      return respond(200, { ok: true, unchanged: true });
    }
    const { error } = await admin.from("organization_members")
      .update({ is_active: body.is_active, updated_by: caller.id })
      .eq("organization_id", organizationId)
      .eq("user_id", targetId);
    if (error) return userError("Perubahan status ditolak. Pastikan tetap ada Admin aktif.", 409);
    return respond(200, { ok: true });
  } catch (_error) {
    return userError("Permintaan tidak dapat diproses. Periksa format atau jaringan.", 400);
  }
});
