"use client";

import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";

type EventType = { id: string; code: string; name: string };
type Template = { id: string; event_type_id: string; name: string; current_version_id: string };

export function NewInvitationForm({
  workspaceId,
  eventTypes,
  templates,
}: {
  workspaceId: string;
  eventTypes: EventType[];
  templates: Template[];
}) {
  const router = useRouter();
  const [eventTypeId, setEventTypeId] = useState(eventTypes[0]?.id ?? "");
  const [templateId, setTemplateId] = useState("");
  const [title, setTitle] = useState("");
  const [startsAt, setStartsAt] = useState("");
  const [endsAt, setEndsAt] = useState("");
  const [timezone, setTimezone] = useState("Asia/Jakarta");
  const [error, setError] = useState("");
  const [submitting, setSubmitting] = useState(false);

  const availableTemplates = useMemo(
    () => templates.filter((template) => template.event_type_id === eventTypeId),
    [templates, eventTypeId],
  );
  const selectedTemplate = availableTemplates.find((template) => template.id === templateId);

  function changeEventType(value: string) {
    setEventTypeId(value);
    setTemplateId("");
  }

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    if (!selectedTemplate) {
      setError("Pilih template yang tersedia untuk kategori acara ini.");
      return;
    }
    setSubmitting(true);
    try {
      const response = await fetch(`/api/v1/workspaces/${workspaceId}/invitations`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          eventTypeId,
          templateId: selectedTemplate.id,
          templateVersionId: selectedTemplate.current_version_id,
          title,
          eventStartsAt: startsAt ? new Date(startsAt).toISOString() : null,
          eventEndsAt: endsAt ? new Date(endsAt).toISOString() : null,
          timezone,
        }),
      });
      const payload = await response.json();
      if (!response.ok) {
        setError(payload?.error?.message ?? "Undangan belum dapat dibuat.");
        return;
      }
      router.push(`/app/invitations/${payload.data.id}`);
      router.refresh();
    } catch {
      setError("Koneksi bermasalah. Periksa jaringan lalu coba lagi.");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <form className="invitation-form" onSubmit={submit}>
      <label htmlFor="invitation-title">Nama undangan</label>
      <input id="invitation-title" value={title} onChange={(event) => setTitle(event.target.value)} minLength={2} maxLength={160} required placeholder="Contoh: Pernikahan Andi & Siti" />

      <label htmlFor="event-type">Jenis acara</label>
      <select id="event-type" value={eventTypeId} onChange={(event) => changeEventType(event.target.value)} required>
        {eventTypes.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
      </select>

      <label htmlFor="template">Template</label>
      <select id="template" value={templateId} onChange={(event) => setTemplateId(event.target.value)} required>
        <option value="">Pilih template</option>
        {availableTemplates.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
      </select>
      {availableTemplates.length === 0 && <p className="field-note">Belum ada template terbit untuk kategori ini.</p>}

      <div className="form-grid">
        <div>
          <label htmlFor="event-start">Waktu mulai (opsional)</label>
          <input id="event-start" type="datetime-local" value={startsAt} onChange={(event) => setStartsAt(event.target.value)} />
        </div>
        <div>
          <label htmlFor="event-end">Waktu selesai (opsional)</label>
          <input id="event-end" type="datetime-local" value={endsAt} onChange={(event) => setEndsAt(event.target.value)} />
        </div>
      </div>

      <label htmlFor="timezone">Zona waktu</label>
      <select id="timezone" value={timezone} onChange={(event) => setTimezone(event.target.value)}>
        <option value="Asia/Jakarta">WIB — Asia/Jakarta</option>
        <option value="Asia/Makassar">WITA — Asia/Makassar</option>
        <option value="Asia/Jayapura">WIT — Asia/Jayapura</option>
        <option value="Asia/Singapore">Asia/Singapore</option>
        <option value="UTC">UTC</option>
      </select>

      {error && <p className="form-message error" role="alert">{error}</p>}
      <button className="primary-button" type="submit" disabled={submitting || !selectedTemplate}>
        {submitting ? "Membuat draft..." : "Buat draft undangan"}
      </button>
      <p className="field-note">Undangan akan tersimpan sebagai draft dan belum dapat diakses publik.</p>
    </form>
  );
}
