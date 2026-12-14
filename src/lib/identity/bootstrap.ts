import type { SupabaseClient } from "@supabase/supabase-js";

function fallbackSlug(slug: string, userId: string) {
  return `${slug.slice(0, 54).replace(/-+$/g, "")}-${userId.slice(0, 8)}`;
}

export async function bootstrapDefaultWorkspace(
  supabase: SupabaseClient,
  userId: string,
  workspaceName: string,
  workspaceSlug: string,
  displayName?: string,
) {
  const firstAttempt = await supabase.rpc("bootstrap_default_workspace", {
    p_name: workspaceName,
    p_slug: workspaceSlug,
  });

  if (firstAttempt.error?.code === "23505") {
    const retry = await supabase.rpc("bootstrap_default_workspace", {
      p_name: workspaceName,
      p_slug: fallbackSlug(workspaceSlug, userId),
    });
    if (retry.error) throw new Error(retry.error.message);
  } else if (firstAttempt.error) {
    throw new Error(firstAttempt.error.message);
  }

  if (displayName) {
    const { error } = await supabase
      .from("profiles")
      .update({ display_name: displayName })
      .eq("id", userId);
    if (error) throw new Error(error.message);
  }
}
