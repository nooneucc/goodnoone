import { NextResponse } from "next/server";
import Ajv2020, { type AnySchema } from "ajv/dist/2020";
import addFormats from "ajv-formats";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type RouteContext = { params: Promise<{ invitationId: string }> };
type ContentInput = {
  expectedVersion?: unknown;
  content?: unknown;
  changeSummary?: unknown;
};

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function fail(status: number, code: string, message: string, requestId: string, details?: unknown[]) {
  return NextResponse.json(
    { error: { code, message, ...(details?.length ? { details } : {}), requestId } },
    { status, headers: { "Cache-Control": "no-store" } },
  );
}

export async function PATCH(request: Request, context: RouteContext) {
  const requestId = crypto.randomUUID();
  const { invitationId } = await context.params;
  if (!UUID_PATTERN.test(invitationId)) {
    return fail(400, "VALIDATION_ERROR", "ID undangan tidak valid.", requestId);
  }

  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) {
    return fail(401, "UNAUTHENTICATED", "Silakan masuk terlebih dahulu.", requestId);
  }

  let body: ContentInput;
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return fail(400, "VALIDATION_ERROR", "Isi permintaan harus berupa objek JSON.", requestId);
    }
    body = parsed as ContentInput;
  } catch {
    return fail(400, "INVALID_JSON", "Format JSON tidak valid.", requestId);
  }

  if (!Number.isInteger(body.expectedVersion) || Number(body.expectedVersion) < 1) {
    return fail(422, "VALIDATION_ERROR", "Nomor versi yang diharapkan tidak valid.", requestId);
  }
  if (!body.content || typeof body.content !== "object" || Array.isArray(body.content)) {
    return fail(422, "VALIDATION_ERROR", "Konten undangan harus berupa objek JSON.", requestId);
  }
  if (body.changeSummary !== undefined && body.changeSummary !== null &&
      (typeof body.changeSummary !== "string" || body.changeSummary.length > 500)) {
    return fail(422, "VALIDATION_ERROR", "Ringkasan perubahan maksimal 500 karakter.", requestId);
  }

  const { data: invitation, error: invitationError } = await supabase
    .from("invitations")
    .select("id, template_version_id, deleted_at")
    .eq("id", invitationId)
    .maybeSingle();

  if (invitationError) {
    return fail(500, "INVITATION_LOOKUP_FAILED", "Undangan tidak dapat diperiksa.", requestId);
  }
  if (!invitation || invitation.deleted_at) {
    return fail(404, "NOT_FOUND", "Undangan tidak ditemukan.", requestId);
  }

  const { data: templateVersion, error: templateError } = await supabase
    .from("template_versions")
    .select("schema_json")
    .eq("id", invitation.template_version_id)
    .maybeSingle();

  if (templateError || !templateVersion?.schema_json) {
    return fail(422, "TEMPLATE_SCHEMA_UNAVAILABLE", "Skema template tidak tersedia untuk validasi.", requestId);
  }

  try {
    const ajv = new Ajv2020({ allErrors: true, strict: true, validateFormats: true });
    addFormats(ajv);
    const validate = ajv.compile(templateVersion.schema_json as AnySchema);
    if (!validate(body.content)) {
      const details = (validate.errors ?? []).slice(0, 10).map((item) => ({
        path: item.instancePath || "/",
        message: item.message ?? "Nilai tidak sesuai skema.",
      }));
      return fail(422, "CONTENT_SCHEMA_INVALID", "Konten tidak sesuai struktur template.", requestId, details);
    }
  } catch {
    return fail(500, "TEMPLATE_SCHEMA_INVALID", "Skema template tidak dapat diproses.", requestId);
  }

  const { data, error } = await supabase.rpc("save_invitation_version", {
    p_invitation_id: invitationId,
    p_expected_version: Number(body.expectedVersion),
    p_content_json: body.content,
    p_change_summary: typeof body.changeSummary === "string" ? body.changeSummary : null,
  });

  if (error) {
    if (error.code === "40001") {
      return fail(409, "VERSION_CONFLICT", "Undangan telah berubah. Muat ulang versi terbaru sebelum menyimpan.", requestId);
    }
    if (error.code === "42501") {
      return fail(403, "FORBIDDEN", "Anda tidak memiliki izin mengubah undangan ini.", requestId);
    }
    if (error.code === "22023" || error.code === "23514") {
      return fail(422, "BUSINESS_RULE_VIOLATION", "Data undangan tidak memenuhi aturan bisnis.", requestId);
    }
    return fail(500, "INVITATION_SAVE_FAILED", "Perubahan undangan belum dapat disimpan.", requestId);
  }

  const saved = Array.isArray(data) ? data[0] : data;
  if (!saved?.version_id || !saved?.version_number) {
    return fail(500, "INVITATION_SAVE_FAILED", "Respons penyimpanan tidak lengkap.", requestId);
  }

  return NextResponse.json(
    { data: { id: invitationId, versionId: saved.version_id, version: saved.version_number }, meta: { requestId } },
    { headers: { "Cache-Control": "no-store" } },
  );
}
