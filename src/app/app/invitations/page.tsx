"use client";

import Link from "next/link";
import { Suspense, useEffect, useState } from "react";
import { useSearchParams, useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { InvitationContentEditor, type InvitationContent } from "@/components/invitation-content-editor";

type Invitation = { id: string; workspace_id: string; title: string; publication_status: string; event_status: string;
  event_starts_at: string | null; event_ends_at: string | null; timezone: string; current_version_id: string | null; template_version_id: string; };
type Version = { id: string; version: number; content_json: InvitationContent; change_summary: string | null; created_at: string };

function slugify(value: string) {
  const slug = value.normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
    .replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 63).replace(/-+$/g, "");
  return slug.length >= 3 ? slug : "undangan-baru";
}

export default function InvitationDetailPage() {
  return <Suspense fallback={<main className="dashboard-shell"><p>Memuat undangan...</p></main>}><InvitationDetailContent /></Suspense>;
}

function InvitationDetailContent() {
  const router = useRouter();
  const params = useSearchParams();
  const invitationId = params.get("id") ?? "";
  const [invitation, setInvitation] = useState<Invitation | null>(null);
  const [currentVersion, setCurrentVersion] = useState<Version | null>(null);
  const [versions, setVersions] = useState<Version[]>([]);
  const [schema, setSchema] = useState<unknown>(null);
  const [slug, setSlug] = useState("");
  const [publicationStatus, setPublicationStatus] = useState("");
  const [publicationError, setPublicationError] = useState("");
  const [publicationPending, setPublicationPending] = useState(false);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!invitationId) return;
    let active = true;
    async function load() {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(invitationId)) {
        throw new Error("ID undangan tidak valid.");
      }
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) { router.replace("/login/"); return; }
      const { data: item, error: invitationError } = await supabase.from("invitations")
        .select("id, workspace_id, title, publication_status, event_status, event_starts_at, event_ends_at, timezone, current_version_id, template_version_id")
        .eq("id", invitationId).is("deleted_at", null).maybeSingle();
      if (invitationError) throw invitationError;
      if (!item) throw new Error("Undangan tidak ditemukan atau Anda tidak memiliki akses.");
      const [{ data: current, error: currentError }, { data: history, error: historyError },
        { data: template, error: templateError }, { data: currentSlug, error: slugError }] = await Promise.all([
        item.current_version_id ? supabase.from("invitation_versions").select("id, version, content_json, change_summary, created_at").eq("id", item.current_version_id).maybeSingle()
          : Promise.resolve({ data: null, error: null }),
        supabase.from("invitation_versions").select("id, version, content_json, change_summary, created_at")
          .eq("invitation_id", item.id).order("version", { ascending: false }).limit(10),
        supabase.from("template_versions").select("schema_json").eq("id", item.template_version_id).maybeSingle(),
        supabase.from("slug_registry").select("slug").eq("invitation_id", item.id).eq("route_kind", "current").maybeSingle(),
      ]);
      if (currentError) throw currentError;
      if (historyError) throw historyError;
      if (templateError) throw templateError;
      if (slugError) throw slugError;
      if (!current || !template?.schema_json) throw new Error("Versi atau skema template tidak tersedia.");
      if (active) {
        setInvitation(item); setCurrentVersion(current as Version); setVersions((history ?? []) as Version[]);
        setSchema(template.schema_json); setSlug(currentSlug?.slug ?? slugify(item.title));
        setPublicationStatus(item.publication_status); setLoading(false);
      }
    }
    load().catch((cause) => { if (active) { setError(cause instanceof Error ? cause.message : "Undangan gagal dimuat."); setLoading(false); } });
    return () => { active = false; };
  }, [invitationId, router]);

  async function publish() {
    if (!invitation) return;
    setPublicationError(""); setPublicationPending(true);
    try {
      const { data, error: publishError } = await createClient().rpc("publish_invitation", {
        p_invitation_id: invitation.id, p_slug: slug.trim().toLowerCase(),
      });
      if (publishError) {
        if (publishError.code === "23505") throw new Error("Slug sudah digunakan. Pilih alamat lain.");
        if (publishError.code === "42501") throw new Error("Anda tidak memiliki izin menerbitkan undangan ini.");
        throw new Error("Undangan belum dapat diterbitkan.");
      }
      const result = Array.isArray(data) ? data[0] : data;
      if (!result?.publication_id || !result?.slug) throw new Error("Respons publikasi tidak lengkap.");
      setSlug(result.slug); setPublicationStatus("published");
    } catch (cause) {
      setPublicationError(cause instanceof Error ? cause.message : "Publikasi gagal.");
    } finally { setPublicationPending(false); }
  }

  async function unpublish() {
    if (!invitation) return;
    setPublicationError(""); setPublicationPending(true);
    try {
      const { error: unpublishError } = await createClient().rpc("unpublish_invitation", { p_invitation_id: invitation.id });
      if (unpublishError) throw new Error(unpublishError.message || "Undangan belum dapat ditarik.");
      setPublicationStatus("unpublished");
    } catch (cause) {
      setPublicationError(cause instanceof Error ? cause.message : "Penarikan publikasi gagal.");
    } finally { setPublicationPending(false); }
  }

  if (!invitationId) return <main className="dashboard-shell"><p className="form-message error">ID undangan tidak ditemukan.</p><Link href="/app/">Kembali ke workspace</Link></main>;

  if (!invitationId) return <main className="dashboard-shell"><p className="form-message error">ID undangan tidak ditemukan.</p></main>;

  return <main className="dashboard-shell">
    <header className="dashboard-header"><Link className="brand" href="/">GOODNOONE<span>®</span></Link><Link className="text-button" href="/app/">Workspace</Link></header>
    {loading ? <p>Memuat undangan...</p> : error ? <section className="workspace-panel"><p className="form-message error">{error}</p><Link href="/app/">Kembali ke workspace</Link></section> : invitation && currentVersion && schema ? <>
      <section className="dashboard-intro compact-intro"><p className="eyebrow">UNDANGAN / DETAIL</p><h1>{invitation.title}</h1>
        <p className="auth-description">Setiap perubahan menghasilkan versi baru. Versi yang sudah diterbitkan tidak berubah sampai Anda menerbitkan ulang.</p></section>
      <section className="workspace-panel invitation-overview">
        <div className="status-line"><span>Status publikasi</span><strong>{publicationStatus}</strong></div>
        <div className="status-line"><span>Status acara</span><strong>{invitation.event_status}</strong></div>
        <div className="status-line"><span>Versi draft aktif</span><strong>v{currentVersion.version}</strong></div>
        <div className="status-line"><span>Waktu acara</span><strong>{invitation.event_starts_at ? new Date(invitation.event_starts_at).toLocaleString("id-ID", { timeZone: invitation.timezone }) : "Belum diatur"}</strong></div>
        <div className="status-line"><span>Zona waktu</span><strong>{invitation.timezone}</strong></div><p className="field-note">ID: {invitation.id}</p>
      </section>
      <section className="workspace-panel publication-panel">
        <p className="eyebrow">PUBLIKASI / TAUTAN PUBLIK</p>
        <label htmlFor="public-slug">Alamat undangan</label>
        <div className="slug-input-row"><span>/invite/?slug=</span><input id="public-slug" value={slug} onChange={(e) => setSlug(e.target.value.toLowerCase().replace(/[^a-z0-9-]/g, "").slice(0, 63))} minLength={3} maxLength={63} /></div>
        {publicationError && <p className="form-message error" role="alert">{publicationError}</p>}
        <div className="publication-actions">
          <button className="primary-button" type="button" onClick={publish} disabled={publicationPending || slug.length < 3}>
            {publicationPending ? "Memproses..." : publicationStatus === "published" ? "Terbitkan versi terbaru" : "Terbitkan undangan"}
          </button>
          {publicationStatus === "published" && <button className="text-button" type="button" onClick={unpublish} disabled={publicationPending}>Tarik publikasi</button>}
        </div>
        {publicationStatus === "published" && <p className="field-note">Undangan sedang tersedia secara publik: <Link href={`/invite/?slug=${encodeURIComponent(slug)}`}>Lihat undangan</Link></p>}
      </section>
      <InvitationContentEditor invitationId={invitation.id} initialVersion={currentVersion.version} initialContent={currentVersion.content_json} schema={schema} />
      <section className="invitation-section version-history"><p className="eyebrow">RIWAYAT / 10 VERSI TERAKHIR</p><div className="invitation-list">
        {versions.map((item) => <div className="invitation-row version-row" key={item.id}><span><strong>Versi {item.version}</strong><small>{item.change_summary ?? "Tanpa ringkasan"} · {new Date(item.created_at).toLocaleString("id-ID")}</small></span>
          {item.id === currentVersion.id && <span className="invitation-status">DRAFT AKTIF</span>}</div>)}
      </div></section>
    </> : null}
  </main>;
}
