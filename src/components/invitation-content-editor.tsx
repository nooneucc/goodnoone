"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";

export type InvitationContent = {
  hero?: { title?: string; subtitle?: string; coverImage?: string | null };
  event?: {
    name?: string;
    startsAt?: string | null;
    endsAt?: string | null;
    timezone?: string;
    venue?: { name?: string; address?: string; mapsUrl?: string };
  };
  hosts?: { names?: string[] };
  schedule?: Array<{ id: string; title: string; startsAt: string | null; endsAt: string | null }>;
  gallery?: string[];
  closing?: { message?: string; signature?: string };
};

export function InvitationContentEditor({
  invitationId,
  initialVersion,
  initialContent,
}: {
  invitationId: string;
  initialVersion: number;
  initialContent: InvitationContent;
}) {
  const router = useRouter();
  const [version, setVersion] = useState(initialVersion);
  const [content, setContent] = useState<InvitationContent>(initialContent);
  const [title, setTitle] = useState(initialContent.hero?.title ?? "");
  const [subtitle, setSubtitle] = useState(initialContent.hero?.subtitle ?? "");
  const [eventName, setEventName] = useState(initialContent.event?.name ?? "");
  const [venueName, setVenueName] = useState(initialContent.event?.venue?.name ?? "");
  const [venueAddress, setVenueAddress] = useState(initialContent.event?.venue?.address ?? "");
  const [hostNames, setHostNames] = useState((initialContent.hosts?.names ?? []).join(", "));
  const [closingMessage, setClosingMessage] = useState(initialContent.closing?.message ?? "");
  const [signature, setSignature] = useState(initialContent.closing?.signature ?? "");
  const [summary, setSummary] = useState("Memperbarui konten undangan");
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");
  const [saving, setSaving] = useState(false);

  async function save(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    setSuccess("");
    setSaving(true);

    const nextContent: InvitationContent = {
      ...content,
      hero: {
        ...content.hero,
        title,
        subtitle,
        coverImage: content.hero?.coverImage ?? null,
      },
      event: {
        ...content.event,
        name: eventName,
        startsAt: content.event?.startsAt ?? null,
        endsAt: content.event?.endsAt ?? null,
        timezone: content.event?.timezone ?? "Asia/Jakarta",
        venue: {
          ...content.event?.venue,
          name: venueName,
          address: venueAddress,
          mapsUrl: content.event?.venue?.mapsUrl ?? "",
        },
      },
      hosts: {
        ...content.hosts,
        names: hostNames.split(",").map((name) => name.trim()).filter(Boolean),
      },
      schedule: content.schedule ?? [],
      gallery: content.gallery ?? [],
      closing: { ...content.closing, message: closingMessage, signature },
    };

    try {
      const response = await fetch(`/api/v1/invitations/${invitationId}/content`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          expectedVersion: version,
          content: nextContent,
          changeSummary: summary,
        }),
      });
      const payload = await response.json();
      if (!response.ok) {
        setError(payload?.error?.message ?? "Konten belum dapat disimpan.");
        return;
      }

      setContent(nextContent);
      setVersion(payload.data.version);
      setSuccess(`Tersimpan sebagai versi ${payload.data.version}.`);
      router.refresh();
    } catch {
      setError("Koneksi bermasalah. Periksa jaringan lalu coba lagi.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="workspace-panel editor-panel">
      <div className="section-heading editor-heading">
        <div>
          <p className="eyebrow">EDITOR / SNAPSHOT</p>
          <h2>Konten undangan</h2>
        </div>
        <span className="invitation-status">VERSI {version}</span>
      </div>
      <form className="invitation-form" onSubmit={save}>
        <label htmlFor="hero-title">Judul utama</label>
        <input id="hero-title" value={title} onChange={(event) => setTitle(event.target.value)} minLength={2} maxLength={120} required />

        <label htmlFor="hero-subtitle">Subjudul</label>
        <input id="hero-subtitle" value={subtitle} onChange={(event) => setSubtitle(event.target.value)} maxLength={180} />

        <label htmlFor="event-name">Nama acara</label>
        <input id="event-name" value={eventName} onChange={(event) => setEventName(event.target.value)} minLength={2} maxLength={120} required />

        <div className="form-grid">
          <div>
            <label htmlFor="venue-name">Nama lokasi</label>
            <input id="venue-name" value={venueName} onChange={(event) => setVenueName(event.target.value)} maxLength={160} />
          </div>
          <div>
            <label htmlFor="hosts">Nama tuan rumah / penyelenggara</label>
            <input id="hosts" value={hostNames} onChange={(event) => setHostNames(event.target.value)} placeholder="Nama 1, Nama 2" />
          </div>
        </div>

        <label htmlFor="venue-address">Alamat lokasi</label>
        <textarea id="venue-address" value={venueAddress} onChange={(event) => setVenueAddress(event.target.value)} maxLength={500} rows={3} />

        <label htmlFor="closing-message">Pesan penutup</label>
        <textarea id="closing-message" value={closingMessage} onChange={(event) => setClosingMessage(event.target.value)} maxLength={1000} rows={3} />

        <label htmlFor="signature">Tanda tangan / nama penyelenggara</label>
        <input id="signature" value={signature} onChange={(event) => setSignature(event.target.value)} maxLength={120} />

        <label htmlFor="change-summary">Ringkasan perubahan</label>
        <input id="change-summary" value={summary} onChange={(event) => setSummary(event.target.value)} maxLength={500} />

        {error && <p className="form-message error" role="alert">{error}</p>}
        {success && <p className="form-message success" role="status">{success}</p>}
        <button className="primary-button" type="submit" disabled={saving}>
          {saving ? "Menyimpan versi..." : "Simpan perubahan"}
        </button>
        <p className="field-note">Setiap penyimpanan membuat snapshot baru. Versi sebelumnya tidak ditimpa.</p>
      </form>
    </section>
  );
}
