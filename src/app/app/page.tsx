"use client";

import Link from "next/link";
import { useEffect, useState } from "react";\nimport { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

type Workspace = { id: string; name: string; slug: string };
type Invitation = { id: string; title: string; publication_status: string; event_starts_at: string | null; created_at: string };

export default function WorkspacePage() {
  const router = useRouter();\n  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [workspace, setWorkspace] = useState<Workspace | null>(null);
  const [displayName, setDisplayName] = useState("");
  const [invitations, setInvitations] = useState<Invitation[]>([]);

  useEffect(() => {
    let active = true;
    async function load() {
      const supabase = createClient();
      const { data: { user }, error: authError } = await supabase.auth.getUser();
      if (authError || !user) { window.location.replace(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/login/`); return; }
      let { data: currentWorkspace, error: workspaceError } = await supabase.from("workspaces")
        .select("id, name, slug").eq("owner_user_id", user.id).eq("is_default", true).maybeSingle();
      if (workspaceError) throw workspaceError;
      if (!currentWorkspace) {
        const { error: bootstrapError } = await supabase.rpc("bootstrap_default_workspace", {
          p_name: "Workspace", p_slug: `workspace-${user.id.slice(0, 8)}`,
        });
        if (bootstrapError) throw bootstrapError;
        const result = await supabase.from("workspaces").select("id, name, slug")
          .eq("owner_user_id", user.id).eq("is_default", true).maybeSingle();
        if (result.error) throw result.error;
        currentWorkspace = result.data;
      }
      if (!currentWorkspace) throw new Error("Workspace belum tersedia.");
      const [{ data: rows, error: listError }, { data: profile, error: profileError }] = await Promise.all([
        supabase.from("invitations").select("id, title, publication_status, event_starts_at, created_at")
          .eq("workspace_id", currentWorkspace.id).is("deleted_at", null).order("created_at", { ascending: false }).limit(20),
        supabase.from("profiles").select("display_name").eq("id", user.id).maybeSingle(),
      ]);
      if (listError) throw listError;
      if (profileError) throw profileError;
      if (active) {
        setWorkspace(currentWorkspace);
        setInvitations(rows ?? []);
        setDisplayName(profile?.display_name ?? "");
        setLoading(false);
      }
    }
    load().catch((cause) => { if (active) { setError(cause instanceof Error ? cause.message : "Workspace gagal dimuat."); setLoading(false); } });
    return () => { active = false; };
  }, []);

  async function logout() {
    const { error: signOutError } = await createClient().auth.signOut();
    if (signOutError) { setError("Logout belum berhasil. Coba lagi."); return; }
    window.location.assign(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/login/`);
  }

  return <main className="dashboard-shell">
    <header className="dashboard-header">
      <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
      <button className="text-button" type="button" onClick={logout}>Keluar</button>
    </header>
    <section className="dashboard-intro">
      <p className="eyebrow">WORKSPACE / FOUNDATION</p>
      <h1>Halo{displayName ? `, ${displayName}` : ""}.</h1>
      <p className="auth-description">Kelola workspace dan seluruh undangan acara Anda.</p>
    </section>
    {error && <p className="form-message error" role="alert">{error}</p>}
    {loading ? <p>Memuat workspace...</p> : <>
      {workspace && <section className="workspace-panel">
        <p className="eyebrow">WORKSPACE UTAMA</p><h2>{workspace.name}</h2>
        <p className="workspace-slug">/{workspace.slug}</p><p className="workspace-id">ID: {workspace.id}</p>
        <div className="status-line"><span>Database</span><strong>Terhubung</strong></div>
        <div className="status-line"><span>Identity</span><strong>Terverifikasi</strong></div>
        <div className="status-line"><span>Workspace</span><strong>Aktif</strong></div>
      </section>}
      <section className="invitation-section">
        <div className="section-heading"><div><p className="eyebrow">WORKSPACE / UNDANGAN</p><h2>Undangan Anda</h2></div>
          {workspace && <Link className="primary-link" href="/app/invitations/new/">Buat undangan <span>↗</span></Link>}
        </div>
        {invitations.length ? <div className="invitation-list">{invitations.map((item) =>
          <Link className="invitation-row" href={`/app/invitations/?id=${item.id}`} key={item.id}>
            <span><strong>{item.title}</strong><small>{item.event_starts_at ? new Date(item.event_starts_at).toLocaleDateString("id-ID") : "Tanggal belum diatur"}</small></span>
            <span className="invitation-status">{item.publication_status}</span>
          </Link>)}</div> : <div className="empty-state"><p>Belum ada undangan di workspace ini.</p>
          {workspace && <Link href="/app/invitations/new/">Buat draft pertama</Link>}</div>}
      </section>
    </>}
  </main>;
}
