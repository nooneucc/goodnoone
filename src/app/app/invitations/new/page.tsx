"use client";

import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import { createClient } from "@/lib/supabase/client";

type EventType = { id: string; code: string; name: string };
type Template = { id: string; event_type_id: string; name: string; current_version_id: string };

export default function NewInvitationPage() {
  const [workspaceId, setWorkspaceId] = useState("");
  const [eventTypes, setEventTypes] = useState<EventType[]>([]);
  const [templates, setTemplates] = useState<Template[]>([]);
  const [eventTypeId, setEventTypeId] = useState("");
  const [templateId, setTemplateId] = useState("");
  const [title, setTitle] = useState("");
  const [startsAt, setStartsAt] = useState("");
  const [endsAt, setEndsAt] = useState("");
  const [timezone, setTimezone] = useState("Asia/Jakarta");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const availableTemplates = useMemo(() => templates.filter((item) => item.event_type_id === eventTypeId), [templates, eventTypeId]);
  const selectedTemplate = availableTemplates.find((item) => item.id === templateId);

  useEffect(() => {
    let active = true;
    async function load() {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) { window.location.replace(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/login/`); return; }
      const { data: workspace, error: workspaceError } = await supabase.from("workspaces").select("id")
        .eq("owner_user_id", user.id).eq("is_default", true).maybeSingle();
      if (workspaceError) throw workspaceError;
      if (!workspace) throw new Error("Workspace belum tersedia.");
      const [{ data: types, error: typeError }, { data: candidates, error: templateError }] = await Promise.all([
        supabase.from("event_types").select("id, code, name").order("sort_order"),
        supabase.from("templates").select("id, event_type_id, name, current_version_id").eq("status", "active").order("sort_order"),
      ]);
      if (typeError) throw typeError;
      if (templateError) throw templateError;
      const current = (candidates ?? []).filter((item) => item.current_version_id);
      const ids = current.map((item) => item.current_version_id as string);
      const { data: published, error: publishedError } = ids.length
        ? await supabase.from("template_versions").select("id").in("id", ids).not("published_at", "is", null)
        : { data: [], error: null };
      if (publishedError) throw publishedError;
      const publishedIds = new Set((published ?? []).map((item) => item.id));
      if (active) {
        setWorkspaceId(workspace.id);
        setEventTypes(types ?? []);
        setTemplates(current.filter((item) => publishedIds.has(item.current_version_id as string)).map((item) => ({
          id: item.id, event_type_id: item.event_type_id, name: item.name, current_version_id: item.current_version_id as string,
        })));
        setEventTypeId(types?.[0]?.id ?? "");
        setLoading(false);
      }
    }
    load().catch((cause) => { if (active) { setError(cause instanceof Error ? cause.message : "Data template gagal dimuat."); setLoading(false); } });
    return () => { active = false; };
  }, []);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault(); setError("");
    if (!selectedTemplate) { setError("Pilih template yang tersedia untuk kategori acara ini."); return; }
    if (startsAt && endsAt && new Date(endsAt) <= new Date(startsAt)) { setError("Waktu selesai harus setelah waktu mulai."); return; }
    setSubmitting(true);
    try {
      const { data, error: createError } = await createClient().rpc("create_invitation_draft", {
        p_workspace_id: workspaceId, p_event_type_id: eventTypeId, p_template_id: selectedTemplate.id,
        p_template_version_id: selectedTemplate.current_version_id, p_title: title.trim(),
        p_event_starts_at: startsAt ? new Date(startsAt).toISOString() : null,
        p_event_ends_at: endsAt ? new Date(endsAt).toISOString() : null, p_timezone: timezone,
      });
      if (createError) throw createError;
      const created = Array.isArray(data) ? data[0] : data;
      if (!created?.invitation_id) throw new Error("Respons pembuatan draft tidak lengkap.");
      window.location.assign(`${process.env.NEXT_PUBLIC_BASE_PATH ?? ""}/app/invitations/?id=${created.invitation_id}`);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Undangan belum dapat dibuat.");
    } finally { setSubmitting(false); }
  }

  return <main className="dashboard-shell">
    <header className="dashboard-header"><Link className="brand" href="/">GOODNOONE<span>®</span></Link><Link className="text-button" href="/app/">Kembali ke workspace</Link></header>
    <section className="dashboard-intro compact-intro"><p className="eyebrow">UNDANGAN / DRAFT BARU</p><h1>Buat undangan.</h1>
      <p className="auth-description">Pilih kategori acara dan template terbit untuk membuat draft pertama.</p></section>
    <section className="workspace-panel form-panel"><p className="eyebrow">WORKSPACE / DRAFT</p>
      {loading ? <p>Memuat kategori dan template...</p> : error && !eventTypes.length ? <p className="form-message error">{error}</p> : templates.length ? <form className="invitation-form" onSubmit={submit}>
        <label htmlFor="invitation-title">Nama undangan</label><input id="invitation-title" value={title} onChange={(e) => setTitle(e.target.value)} minLength={2} maxLength={160} required placeholder="Contoh: Pernikahan Andi & Siti" />
        <label htmlFor="event-type">Jenis acara</label><select id="event-type" value={eventTypeId} onChange={(e) => { setEventTypeId(e.target.value); setTemplateId(""); }} required>{eventTypes.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}</select>
        <label htmlFor="template">Template</label><select id="template" value={templateId} onChange={(e) => setTemplateId(e.target.value)} required><option value="">Pilih template</option>{availableTemplates.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}</select>
        <div className="form-grid"><div><label htmlFor="event-start">Waktu mulai (opsional)</label><input id="event-start" type="datetime-local" value={startsAt} onChange={(e) => setStartsAt(e.target.value)} /></div>
        <div><label htmlFor="event-end">Waktu selesai (opsional)</label><input id="event-end" type="datetime-local" value={endsAt} onChange={(e) => setEndsAt(e.target.value)} /></div></div>
        <label htmlFor="timezone">Zona waktu</label><select id="timezone" value={timezone} onChange={(e) => setTimezone(e.target.value)}><option value="Asia/Jakarta">WIB — Asia/Jakarta</option><option value="Asia/Makassar">WITA — Asia/Makassar</option><option value="Asia/Jayapura">WIT — Asia/Jayapura</option><option value="Asia/Singapore">Asia/Singapore</option><option value="UTC">UTC</option></select>
        {error && <p className="form-message error" role="alert">{error}</p>}
        <button className="primary-button" type="submit" disabled={submitting || !selectedTemplate}>{submitting ? "Membuat draft..." : "Buat draft undangan"}</button>
        <p className="field-note">Undangan tersimpan sebagai draft dan belum dapat diakses publik.</p>
      </form> : <p>Belum ada template terbit untuk kategori acara ini.</p>}
    </section>
  </main>;
}
