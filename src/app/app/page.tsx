import Link from "next/link";
import { redirect } from "next/navigation";
import { signOut } from "@/app/auth/actions";
import { createClient } from "@/lib/supabase/server";
import { bootstrapDefaultWorkspace } from "@/lib/identity/bootstrap";

export const dynamic = "force-dynamic";
export const metadata = { title: "Workspace — GOODNOONE" };

export default async function WorkspacePage() {
  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();

  if (userError || !user) redirect("/login");

  let { data: workspace } = await supabase
    .from("workspaces")
    .select("id, name, slug")
    .eq("owner_user_id", user.id)
    .eq("is_default", true)
    .maybeSingle();

  if (!workspace) {
    try {
      await bootstrapDefaultWorkspace(
        supabase,
        user.id,
        "Workspace",
        `workspace-${user.id.slice(0, 8)}`,
      );
      const result = await supabase
        .from("workspaces")
        .select("id, name, slug")
        .eq("owner_user_id", user.id)
        .eq("is_default", true)
        .maybeSingle();
      workspace = result.data;
    } catch {
      redirect("/login?error=workspace");
    }
  }

  const { data: invitations } = workspace
    ? await supabase
        .from("invitations")
        .select("id, title, publication_status, event_starts_at, created_at")
        .eq("workspace_id", workspace.id)
        .is("deleted_at", null)
        .order("created_at", { ascending: false })
        .limit(20)
    : { data: [] };

  const { data: profile } = await supabase
    .from("profiles")
    .select("display_name")
    .eq("id", user.id)
    .maybeSingle();

  return (
    <main className="dashboard-shell">
      <header className="dashboard-header">
        <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
        <form action={signOut}><button className="text-button" type="submit">Keluar</button></form>
      </header>

      <section className="dashboard-intro">
        <p className="eyebrow">WORKSPACE / FOUNDATION</p>
        <h1>Halo{profile?.display_name ? `, ${profile.display_name}` : ""}.</h1>
        <p className="auth-description">Akun Anda sudah terhubung dengan fondasi workspace GOODNOONE.</p>
      </section>

      <section className="workspace-panel">
        <p className="eyebrow">WORKSPACE UTAMA</p>
        {workspace ? (
          <>
            <h2>{workspace.name}</h2>
            <p className="workspace-slug">/{workspace.slug}</p>
            <p className="workspace-id">ID: {workspace.id}</p>
          </>
        ) : (
          <p>Workspace belum dapat dimuat. Silakan masuk kembali.</p>
        )}
        <div className="status-line"><span>Database</span><strong>Terhubung</strong></div>
        <div className="status-line"><span>Identity</span><strong>Terverifikasi</strong></div>
        <div className="status-line"><span>Workspace</span><strong>{workspace ? "Aktif" : "Belum tersedia"}</strong></div>
      </section>

      <section className="invitation-section">
        <div className="section-heading">
          <div>
            <p className="eyebrow">WORKSPACE / UNDANGAN</p>
            <h2>Undangan Anda</h2>
          </div>
          {workspace && <Link className="primary-link" href="/app/invitations/new">Buat undangan <span>↗</span></Link>}
        </div>
        {invitations?.length ? (
          <div className="invitation-list">
            {invitations.map((invitation) => (
              <Link className="invitation-row" href={`/app/invitations/${invitation.id}`} key={invitation.id}>
                <span><strong>{invitation.title}</strong><small>{invitation.event_starts_at ? new Date(invitation.event_starts_at).toLocaleDateString("id-ID") : "Tanggal belum diatur"}</small></span>
                <span className="invitation-status">{invitation.publication_status}</span>
              </Link>
            ))}
          </div>
        ) : (
          <div className="empty-state">
            <p>Belum ada undangan di workspace ini.</p>
            {workspace && <Link href="/app/invitations/new">Buat draft pertama</Link>}
          </div>
        )}
      </section>
    </main>
  );
}
