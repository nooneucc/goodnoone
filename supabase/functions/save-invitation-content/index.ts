import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
import * as Ajv2020Module from "npm:ajv@8.17.1/dist/2020.js";
import * as addFormatsModule from "npm:ajv-formats@3.0.1";

type AjvConstructor = new (options: { allErrors: boolean; strict: boolean; validateFormats: boolean }) => {
  compile(schema: unknown): ((value: unknown) => boolean) & { errors?: Array<{ instancePath: string; message?: string }> };
};
const Ajv2020 = (Ajv2020Module as unknown as { default: AjvConstructor }).default;
const addFormats = (addFormatsModule as unknown as { default: (ajv: unknown) => void }).default;

const allowedOrigins = new Set([
  "https://nooneucc.github.io",
  "http://localhost:3000",
]);

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function corsHeaders(origin: string | null) {
  const allowedOrigin = origin && allowedOrigins.has(origin) ? origin : "";
  return {
    ...(allowedOrigin ? { "Access-Control-Allow-Origin": allowedOrigin } : {}),
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function json(status: number, body: unknown, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get("origin");
  if (request.method === "OPTIONS") {
    if (origin && !allowedOrigins.has(origin)) return new Response("Origin not allowed", { status: 403 });
    return new Response("ok", { headers: corsHeaders(origin) });
  }
  if (request.method !== "POST") return json(405, { error: { code: "METHOD_NOT_ALLOWED" } }, origin);
  if (origin && !allowedOrigins.has(origin)) return json(403, { error: { code: "ORIGIN_NOT_ALLOWED" } }, origin);

  const authorization = request.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json(401, { error: { code: "UNAUTHENTICATED", message: "Silakan masuk terlebih dahulu." } }, origin);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const publishableKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  if (!supabaseUrl || !publishableKey) {
    return json(500, { error: { code: "SERVER_CONFIGURATION_ERROR" } }, origin);
  }

  const supabase = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) {
    return json(401, { error: { code: "UNAUTHENTICATED", message: "Sesi tidak valid. Silakan masuk kembali." } }, origin);
  }

  let body: { invitationId?: unknown; expectedVersion?: unknown; content?: unknown; changeSummary?: unknown };
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return json(400, { error: { code: "INVALID_JSON", message: "Isi permintaan harus berupa objek JSON." } }, origin);
    }
    body = parsed as typeof body;
  } catch {
    return json(400, { error: { code: "INVALID_JSON", message: "Format JSON tidak valid." } }, origin);
  }

  if (typeof body.invitationId !== "string" || !UUID_PATTERN.test(body.invitationId)) {
    return json(422, { error: { code: "VALIDATION_ERROR", message: "ID undangan tidak valid." } }, origin);
  }
  if (!Number.isInteger(body.expectedVersion) || Number(body.expectedVersion) < 1) {
    return json(422, { error: { code: "VALIDATION_ERROR", message: "Nomor versi tidak valid." } }, origin);
  }
  if (!body.content || typeof body.content !== "object" || Array.isArray(body.content)) {
    return json(422, { error: { code: "VALIDATION_ERROR", message: "Konten harus berupa objek JSON." } }, origin);
  }
  if (body.changeSummary !== undefined && body.changeSummary !== null &&
      (typeof body.changeSummary !== "string" || body.changeSummary.length > 500)) {
    return json(422, { error: { code: "VALIDATION_ERROR", message: "Ringkasan perubahan maksimal 500 karakter." } }, origin);
  }

  const { data: invitation, error: invitationError } = await supabase
    .from("invitations")
    .select("id, template_version_id, deleted_at")
    .eq("id", body.invitationId)
    .maybeSingle();

  if (invitationError) return json(500, { error: { code: "INVITATION_LOOKUP_FAILED" } }, origin);
  if (!invitation || invitation.deleted_at) return json(404, { error: { code: "NOT_FOUND", message: "Undangan tidak ditemukan." } }, origin);

  const { data: templateVersion, error: templateError } = await supabase
    .from("template_versions")
    .select("schema_json")
    .eq("id", invitation.template_version_id)
    .maybeSingle();

  if (templateError || !templateVersion?.schema_json) {
    return json(422, { error: { code: "TEMPLATE_SCHEMA_UNAVAILABLE", message: "Skema template tidak tersedia." } }, origin);
  }

  try {
    const ajv = new Ajv2020({ allErrors: true, strict: true, validateFormats: true });
    addFormats(ajv);
    const validate = ajv.compile(templateVersion.schema_json);
    if (!validate(body.content)) {
      const details = (validate.errors ?? []).slice(0, 10).map((item: { instancePath: string; message?: string }) => ({
        path: item.instancePath || "/",
        message: item.message ?? "Nilai tidak sesuai skema.",
      }));
      return json(422, { error: { code: "CONTENT_SCHEMA_INVALID", message: "Konten tidak sesuai struktur template.", details } }, origin);
    }
  } catch {
    return json(500, { error: { code: "TEMPLATE_SCHEMA_INVALID", message: "Skema template tidak dapat diproses." } }, origin);
  }

  const { data, error: saveError } = await supabase.rpc("save_invitation_version", {
    p_invitation_id: body.invitationId,
    p_expected_version: Number(body.expectedVersion),
    p_content_json: body.content,
    p_change_summary: typeof body.changeSummary === "string" ? body.changeSummary : null,
  });

  if (saveError) {
    if (saveError.code === "40001") return json(409, { error: { code: "VERSION_CONFLICT", message: "Undangan telah berubah. Muat ulang versi terbaru." } }, origin);
    if (saveError.code === "42501") return json(403, { error: { code: "FORBIDDEN", message: "Anda tidak memiliki izin mengubah undangan ini." } }, origin);
    if (saveError.code === "22023" || saveError.code === "23514") return json(422, { error: { code: "BUSINESS_RULE_VIOLATION", message: "Data undangan tidak memenuhi aturan bisnis." } }, origin);
    return json(500, { error: { code: "INVITATION_SAVE_FAILED", message: "Perubahan undangan belum dapat disimpan." } }, origin);
  }

  const saved = Array.isArray(data) ? data[0] : data;
  if (!saved?.version_id || !saved?.version_number) {
    return json(500, { error: { code: "INVITATION_SAVE_FAILED", message: "Respons penyimpanan tidak lengkap." } }, origin);
  }

  return json(200, { data: { id: body.invitationId, versionId: saved.version_id, version: saved.version_number } }, origin);
});
