"use client";

import Link from "next/link";
import { useEffect, useState, useSyncExternalStore } from "react";
import { createClient } from "@/lib/supabase/client";
import { InvitationContentEditor, type InvitationContent } from "@/components/invitation-content-editor";

type Invitation = { id: string; workspace_id: string; title: string; publication_status: string; event_status: string;
  event_starts_at: string | null; event_ends_at: string | null; timezone: string; current_version_id: string | null; };
type Version = { id: string; version: number; content_json: InvitationContent; change_summary: string | null; created_at: string };

function subscribeToLocation(callback: () => void) {
  window.addEventListener("popstate", callback);
  return () => window.removeEventListener("popstate", callback);
}
function getSearchSnapshot() { return window.location.search; }
function getServerSearchSnapshot() { return ""; }

export default function InvitationDetailPage() {
  const search = useSyncExternalStore(subscribeToLocation, getSearchSnapshot, getServerSearchSnapshot);
  const invitationId = new URLSearchParams(search).get("id") ?? "";
  const [invitation, setInvitation] = useState<Invitation | null>(null);
  const [currentVersion, setCurrentVersion] = useState<Version | null>(null);
  const [versions, setVersions] = useState<Version[]>([]);
  const [schema, setSchema] = useState<unknown>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;
    async function load() {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(invitationId)) {
        throw new Error("ID undangan tidak valid.");
      }
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) { window.location.assign(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/login/`); return; }
      const { data: item, error: invitationError } = await supabase.from("invitations")
        .select("id, workspace_id, title, publication_status, event_status, event_starts_at, event_ends_at, timezone, current_version_id, template_version_id")
        .eq("id", invitationId).is("deleted_at", null).maybeSingle();
      if (invitationError) throw invitationError;
      if (!item) throw new Error("Undangan tidak ditemukan atau Anda tidak memiliki akses.");
      const [{ data: current, error: currentError }, { data: history, error: historyError }, { data: template, error: templateError }] = await Promise.all([
        item.current_version_id ? supabase.from("invitation_versions").select("id, version, content_json, change_summary, created_at").eq("id", item.current_version_id).maybeSingle()
          : Promise.resolve({ data: null, error: null }),
        supabase.from("invitation_versions").select("id, version, content_json, change_summary, created_at")
          .eq("invitation_id", item.id).order("version", { ascending: false }).limit(10),
        supabase.from("template_versions").select("schema_json").eq("id", item.template_version_id).maybeSingle(),
      ]);
      if (currentError) throw currentError;
      if (historyError) throw historyError;
      if (templateError) throw templateError;
      if (!current || !template?.schema_json) throw new Error("Versi atau skema template tidak tersedia.");
      if (active) { setInvitation(item); setCurrentVersion(current as Version); setVersions((history ?? []) as Version[]); setSchema(template.schema_json); setLoading(false); }
    }
    load().catch((cause) => { if (active) { setError(cause instanceof Error ? cause.message : "Undangan gagal dimuat."); setLoading(false); } });
    return () => { active = false; };
  }, [invitationId]);

  return <main className="dashboard-shell">
    <header className="dashboard-header"><Link className="brand" href="/">GOODNOONE<span>®</span></Link><Link className="text-button" href="/app/">Workspace</Link></header>
    {loading ? <p>Memuat undangan...</p> : error ? <section className="workspace-panel"><p className="form-message error">{error}</p><Link href="/app/">Kembali ke workspace</Link></section> : invitation && currentVersion && schema ? <>
      <section className="dashboard-intro compact-intro"><p className="eyebrow">UNDANGAN / DETAIL</p><h1>{invitation.title}</h1>
        <p className="auth-description">Draft tersimpan privat. Setiap perubahan menghasilkan versi baru yang tidak menimpa snapshot sebelumnya.</p></section>
      <section className="workspace-panel invitation-overview">
        <div className="status-line"><span>Status publikasi</span><strong>{invitation.publication_status}</strong></div>
        <div className="status-line"><span>Status acara</span><strong>{invitation.event_status}</strong></div>
        <div className="status-line"><span>Versi konten aktif</span><strong>v{currentVersion.version}</strong></div>
        <div className="status-line"><span>Waktu acara</span><strong>{invitation.event_starts_at ? new Date(invitation.event_starts_at).toLocaleString("id-ID", { timeZone: invitation.timezone }) : "Belum diatur"}</strong></div>
        <div className="status-line"><span>Zona waktu</span><strong>{invitation.timezone}</strong></div><p className="field-note">ID: {invitation.id}</p>
      </section>
      <InvitationContentEditor invitationId={invitation.id} initialVersion={currentVersion.version} initialContent={currentVersion.content_json} schema={schema} />
      <section className="invitation-section version-history"><p className="eyebrow">RIWAYAT / 10 VERSI TERAKHIR</p><div className="invitation-list">
        {versions.map((item) => <div className="invitation-row version-row" key={item.id}><span><strong>Versi {item.version}</strong><small>{item.change_summary ?? "Tanpa ringkasan"} · {new Date(item.created_at).toLocaleString("id-ID")}</small></span>
          {item.id === currentVersion.id && <span className="invitation-status">AKTIF</span>}</div>)}
      </div></section>
    </> : null}
  </main>;
}
