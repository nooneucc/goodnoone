import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export default async function InvitationDetailPage({ params }: { params: Promise<{ invitationId: string }> }) {
  const { invitationId } = await params;
  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) redirect("/login");

  const { data: invitation, error } = await supabase
    .from("invitations")
    .select("id, workspace_id, title, publication_status, event_status, event_starts_at, event_ends_at, timezone, current_version_id, created_at, updated_at")
    .eq("id", invitationId)
    .is("deleted_at", null)
    .maybeSingle();

  if (error || !invitation) notFound();

  const { data: version } = invitation.current_version_id
    ? await supabase.from("invitation_versions")
        .select("id, version, change_summary, created_at")
        .eq("id", invitation.current_version_id)
        .maybeSingle()
    : { data: null };

  return (
    <main className="dashboard-shell">
      <header className="dashboard-header">
        <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
        <Link className="text-button" href="/app">Workspace</Link>
      </header>
      <section className="dashboard-intro compact-intro">
        <p className="eyebrow">UNDANGAN / DETAIL DRAFT</p>
        <h1>{invitation.title}</h1>
        <p className="auth-description">Draft berhasil disimpan. Perubahan konten dan publikasi akan ditambahkan pada tahap berikutnya.</p>
      </section>
      <section className="workspace-panel">
        <div className="status-line"><span>Status publikasi</span><strong>{invitation.publication_status}</strong></div>
        <div className="status-line"><span>Status acara</span><strong>{invitation.event_status}</strong></div>
        <div className="status-line"><span>Versi konten</span><strong>{version ? `v${version.version}` : "Belum tersedia"}</strong></div>
        <div className="status-line"><span>Waktu acara</span><strong>{invitation.event_starts_at ? new Date(invitation.event_starts_at).toLocaleString("id-ID", { timeZone: invitation.timezone }) : "Belum diatur"}</strong></div>
        <div className="status-line"><span>Zona waktu</span><strong>{invitation.timezone}</strong></div>
        <p className="field-note">ID: {invitation.id}</p>
      </section>
    </main>
  );
}
