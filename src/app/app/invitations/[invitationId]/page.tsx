import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { InvitationContentEditor, type InvitationContent } from "@/components/invitation-content-editor";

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

  const [{ data: currentVersion }, { data: versions }] = await Promise.all([
    invitation.current_version_id
      ? supabase.from("invitation_versions")
          .select("id, version, content_json, change_summary, created_at")
          .eq("id", invitation.current_version_id)
          .maybeSingle()
      : Promise.resolve({ data: null }),
    supabase.from("invitation_versions")
      .select("id, version, change_summary, created_at")
      .eq("invitation_id", invitation.id)
      .order("version", { ascending: false })
      .limit(10),
  ]);

  if (!currentVersion) notFound();

  const content = currentVersion.content_json as InvitationContent;

  return (
    <main className="dashboard-shell">
      <header className="dashboard-header">
        <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
        <Link className="text-button" href="/app">Workspace</Link>
      </header>
      <section className="dashboard-intro compact-intro">
        <p className="eyebrow">UNDANGAN / DETAIL</p>
        <h1>{invitation.title}</h1>
        <p className="auth-description">Draft disimpan secara privat. Setiap perubahan konten menghasilkan versi baru yang tidak menimpa snapshot sebelumnya.</p>
      </section>
      <section className="workspace-panel invitation-overview">
        <div className="status-line"><span>Status publikasi</span><strong>{invitation.publication_status}</strong></div>
        <div className="status-line"><span>Status acara</span><strong>{invitation.event_status}</strong></div>
        <div className="status-line"><span>Versi konten aktif</span><strong>v{currentVersion.version}</strong></div>
        <div className="status-line"><span>Waktu acara</span><strong>{invitation.event_starts_at ? new Date(invitation.event_starts_at).toLocaleString("id-ID", { timeZone: invitation.timezone }) : "Belum diatur"}</strong></div>
        <div className="status-line"><span>Zona waktu</span><strong>{invitation.timezone}</strong></div>
        <p className="field-note">ID: {invitation.id}</p>
      </section>

      <InvitationContentEditor
        invitationId={invitation.id}
        initialVersion={currentVersion.version}
        initialContent={content}
      />

      <section className="invitation-section version-history">
        <p className="eyebrow">RIWAYAT / 10 VERSI TERAKHIR</p>
        <div className="invitation-list">
          {(versions ?? []).map((version) => (
            <div className="invitation-row version-row" key={version.id}>
              <span><strong>Versi {version.version}</strong><small>{version.change_summary ?? "Tanpa ringkasan"} · {new Date(version.created_at).toLocaleString("id-ID")}</small></span>
              {version.id === currentVersion.id && <span className="invitation-status">AKTIF</span>}
            </div>
          ))}
        </div>
      </section>
    </main>
  );
}
