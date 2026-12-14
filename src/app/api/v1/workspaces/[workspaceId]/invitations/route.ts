import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type RouteContext = {
  params: Promise<{ workspaceId: string }>;
};

type DraftInput = {
  eventTypeId?: unknown;
  templateId?: unknown;
  templateVersionId?: unknown;
  title?: unknown;
  eventStartsAt?: unknown;
  eventEndsAt?: unknown;
  timezone?: unknown;
};

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function responseError(status: number, code: string, message: string, requestId: string) {
  return NextResponse.json(
    { error: { code, message, requestId } },
    { status, headers: { "Cache-Control": "no-store" } },
  );
}

function parseDate(value: unknown): string | null | undefined {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value !== "string" || !/T.*(?:Z|[+-]\d{2}:\d{2})$/i.test(value)) return undefined;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? undefined : date.toISOString();
}

function validTimezone(value: unknown): value is string {
  if (typeof value !== "string" || value.trim().length < 3 || value.trim().length > 80) return false;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: value.trim() }).format(0);
    return true;
  } catch {
    return false;
  }
}

export async function GET(_request: Request, context: RouteContext) {
  const requestId = crypto.randomUUID();
  const { workspaceId } = await context.params;
  if (!UUID_PATTERN.test(workspaceId)) {
    return responseError(400, "VALIDATION_ERROR", "ID workspace tidak valid.", requestId);
  }

  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) {
    return responseError(401, "UNAUTHENTICATED", "Silakan masuk terlebih dahulu.", requestId);
  }

  const { data: workspace, error: workspaceError } = await supabase
    .from("workspaces")
    .select("id")
    .eq("id", workspaceId)
    .maybeSingle();

  if (workspaceError) {
    return responseError(500, "WORKSPACE_LOOKUP_FAILED", "Workspace tidak dapat diperiksa.", requestId);
  }
  if (!workspace) {
    return responseError(404, "NOT_FOUND", "Workspace tidak ditemukan.", requestId);
  }

  const { data, error } = await supabase
    .from("invitations")
    .select("id, title, publication_status, event_status, event_starts_at, timezone, current_version_id, created_at, updated_at")
    .eq("workspace_id", workspaceId)
    .is("deleted_at", null)
    .order("created_at", { ascending: false })
    .limit(50);

  if (error) {
    return responseError(500, "INVITATION_LIST_FAILED", "Daftar undangan tidak dapat dimuat.", requestId);
  }

  return NextResponse.json(
    { data: data ?? [], meta: { requestId, limit: 50 } },
    { headers: { "Cache-Control": "private, no-store" } },
  );
}

export async function POST(request: Request, context: RouteContext) {
  const requestId = crypto.randomUUID();
  const { workspaceId } = await context.params;
  if (!UUID_PATTERN.test(workspaceId)) {
    return responseError(400, "VALIDATION_ERROR", "ID workspace tidak valid.", requestId);
  }

  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) {
    return responseError(401, "UNAUTHENTICATED", "Silakan masuk terlebih dahulu.", requestId);
  }

  let body: DraftInput;
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return responseError(400, "VALIDATION_ERROR", "Isi permintaan harus berupa objek JSON.", requestId);
    }
    body = parsed as DraftInput;
  } catch {
    return responseError(400, "INVALID_JSON", "Format JSON tidak valid.", requestId);
  }

  if (
    typeof body.eventTypeId !== "string" || !UUID_PATTERN.test(body.eventTypeId) ||
    typeof body.templateId !== "string" || !UUID_PATTERN.test(body.templateId) ||
    typeof body.templateVersionId !== "string" || !UUID_PATTERN.test(body.templateVersionId)
  ) {
    return responseError(422, "VALIDATION_ERROR", "Kategori dan versi template wajib dipilih.", requestId);
  }

  if (typeof body.title !== "string" || body.title.trim().length < 2 || body.title.trim().length > 160) {
    return responseError(422, "VALIDATION_ERROR", "Judul undangan harus terdiri dari 2–160 karakter.", requestId);
  }

  const eventStartsAt = parseDate(body.eventStartsAt);
  const eventEndsAt = parseDate(body.eventEndsAt);
  if (eventStartsAt === undefined || eventEndsAt === undefined) {
    return responseError(422, "VALIDATION_ERROR", "Tanggal acara harus menggunakan ISO 8601 dengan zona waktu.", requestId);
  }
  if (eventStartsAt && eventEndsAt && new Date(eventEndsAt) <= new Date(eventStartsAt)) {
    return responseError(422, "VALIDATION_ERROR", "Waktu selesai harus setelah waktu mulai.", requestId);
  }

  const timezone = body.timezone === undefined ? "Asia/Jakarta" : body.timezone;
  if (!validTimezone(timezone)) {
    return responseError(422, "VALIDATION_ERROR", "Zona waktu tidak valid.", requestId);
  }

  const { data, error } = await supabase.rpc("create_invitation_draft", {
    p_workspace_id: workspaceId,
    p_event_type_id: body.eventTypeId,
    p_template_id: body.templateId,
    p_template_version_id: body.templateVersionId,
    p_title: body.title.trim(),
    p_event_starts_at: eventStartsAt,
    p_event_ends_at: eventEndsAt,
    p_timezone: timezone.trim(),
  });

  if (error) {
    if (error.code === "42501") {
      return responseError(403, "FORBIDDEN", "Anda tidak memiliki izin membuat undangan di workspace ini.", requestId);
    }
    if (error.code === "23505") {
      return responseError(409, "CONFLICT", "Terjadi konflik saat membuat undangan. Coba lagi.", requestId);
    }
    if (error.code === "22023" || error.code === "23503" || error.code === "23514") {
      return responseError(422, "BUSINESS_RULE_VIOLATION", "Kategori, template, versi, atau data acara tidak sesuai.", requestId);
    }
    return responseError(500, "INVITATION_CREATE_FAILED", "Undangan belum dapat dibuat.", requestId);
  }

  const created = Array.isArray(data) ? data[0] : data;
  if (!created?.invitation_id || !created?.version_id) {
    return responseError(500, "INVITATION_CREATE_FAILED", "Respons pembuatan undangan tidak lengkap.", requestId);
  }

  return NextResponse.json(
    {
      data: {
        id: created.invitation_id,
        currentVersionId: created.version_id,
        version: created.version_number,
        status: "draft",
      },
      meta: { requestId },
    },
    { status: 201, headers: { "Cache-Control": "no-store" } },
  );
}
