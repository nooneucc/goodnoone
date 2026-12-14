import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { bootstrapDefaultWorkspace } from "@/lib/identity/bootstrap";

function safeWorkspaceName(value: string | null) {
  const name = (value ?? "Workspace").trim();
  return name.length >= 2 && name.length <= 120 ? name : "Workspace";
}

function safeSlug(value: string | null) {
  const slug = (value ?? "").toLowerCase();
  return /^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(slug) ? slug : "workspace-baru";
}

export async function GET(request: NextRequest) {
  const url = new URL(request.url);
  const code = url.searchParams.get("code");

  if (!code) {
    return NextResponse.redirect(new URL("/login?error=confirmation", request.url));
  }

  const supabase = await createClient();
  const { error: exchangeError } = await supabase.auth.exchangeCodeForSession(code);
  if (exchangeError) {
    return NextResponse.redirect(new URL("/login?error=confirmation", request.url));
  }

  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError || !user) {
    return NextResponse.redirect(new URL("/login?error=confirmation", request.url));
  }

  try {
    await bootstrapDefaultWorkspace(
      supabase,
      user.id,
      safeWorkspaceName(url.searchParams.get("workspace")),
      safeSlug(url.searchParams.get("slug")),
      (url.searchParams.get("name") ?? "").trim().slice(0, 120) || undefined,
    );
  } catch {
    await supabase.auth.signOut();
    return NextResponse.redirect(new URL("/login?error=workspace", request.url));
  }

  return NextResponse.redirect(new URL("/app", request.url));
}
