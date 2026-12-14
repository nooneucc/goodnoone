"use client";

import Link from "next/link";
import { Suspense, useEffect, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import type { InvitationContent } from "@/components/invitation-content-editor";

type PublicInvitation = {
  slug: string;
  route_kind: "current" | "alias";
  redirect_to: string | null;
  invitation_id: string;
  title: string;
  event_starts_at: string | null;
  event_ends_at: string | null;
  timezone: string;
  content_json: InvitationContent;
  rsvp_enabled: boolean;
  public_fields_json: Record<string, unknown>;
  published_at: string;
};

function formatDate(value: string | null, timezone: string) {
  if (!value) return "";
  try {
    return new Intl.DateTimeFormat("id-ID", { dateStyle: "full", timeStyle: "short", timeZone: timezone }).format(new Date(value));
  } catch { return new Date(value).toLocaleString("id-ID"); }
}

export default function PublicInvitationPage() {
  return <Suspense fallback={<main className="public-page"><p>Memuat undangan...</p></main>}><PublicInvitationContent /></Suspense>;
}

function PublicInvitationContent() {
  const router = useRouter();
  const params = useSearchParams();
  const slug = (params.get("slug") ?? "").toLowerCase();
  const [invitation, setInvitation] = useState<PublicInvitation | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!slug) return;
    let active = true;
    async function load() {
      if (!/^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(slug)) throw new Error("Alamat undangan tidak valid.");
      const { data, error: queryError } = await createClient().from("published_invitations")
        .select("slug, route_kind, redirect_to, invitation_id, title, event_starts_at, event_ends_at, timezone, content_json, rsvp_enabled, public_fields_json, published_at")
        .eq("slug", slug).maybeSingle();
      if (queryError) throw queryError;
      if (!data) throw new Error("Undangan tidak ditemukan atau belum diterbitkan.");
      if (data.route_kind === "alias" && data.redirect_to) {
        router.replace(`/invite/?slug=${encodeURIComponent(data.redirect_to)}`);
        return;
      }
      if (active) { setInvitation(data as PublicInvitation); setLoading(false); }
    }
    load().catch((cause) => { if (active) { setError(cause instanceof Error ? cause.message : "Undangan gagal dimuat."); setLoading(false); } });
    return () => { active = false; };
  }, [slug, router]);

  if (!slug) return <main className="public-page"><section className="public-shell public-error"><h1>Alamat undangan tidak lengkap.</h1></section></main>;\n  if (loading) return <main className="public-page"><p className="public-loading">Memuat undangan...</p></main>;
  if (error || !invitation) return <main className="public-page"><section className="public-shell public-error">
    <Link className="brand" href="/">GOODNOONE<span>®</span></Link><p className="eyebrow">UNDANGAN DIGITAL</p>
    <h1>Undangan tidak tersedia.</h1><p>{error || "Undangan tidak ditemukan."}</p>
  </section></main>;

  const content = invitation.content_json;
  const heroTitle = content.hero?.title || invitation.title;
  const eventName = content.event?.name || invitation.title;
  const venue = content.event?.venue;

  return <main className="public-page">
    <article className="public-shell">
      <header className="public-topline"><Link className="brand" href="/">GOODNOONE<span>®</span></Link><span>UNDANGAN DIGITAL</span></header>
      <section className="public-hero">
        <p className="eyebrow">DENGAN HORMAT KAMI MENGUNDANG</p>
        <h1>{heroTitle}</h1>
        {content.hero?.subtitle && <p className="public-subtitle">{content.hero.subtitle}</p>}
        {content.hosts?.names?.length ? <p className="public-hosts">{content.hosts.names.join(" & ")}</p> : null}
        <div className="public-event-meta">
          {invitation.event_starts_at && <p>{formatDate(invitation.event_starts_at, invitation.timezone)}</p>}
          {venue?.name && <p>{venue.name}</p>}
          {venue?.address && <p>{venue.address}</p>}
        </div>
      </section>

      <section className="public-section public-event-section">
        <p className="eyebrow">TENTANG ACARA</p><h2>{eventName}</h2>
        {content.event?.startsAt && <p>{formatDate(content.event.startsAt, content.event.timezone || invitation.timezone)}</p>}
        {venue?.mapsUrl && <a className="public-map-link" href={venue.mapsUrl} target="_blank" rel="noreferrer">Buka petunjuk lokasi ↗</a>}
      </section>

      {content.schedule?.length ? <section className="public-section">
        <p className="eyebrow">SUSUNAN ACARA</p><div className="public-schedule">
          {content.schedule.map((item) => <div className="public-schedule-row" key={item.id}>
            <strong>{item.title}</strong><span>{item.startsAt ? formatDate(item.startsAt, invitation.timezone) : "Waktu menyusul"}</span>
          </div>)}
        </div>
      </section> : null}

      {content.closing?.message && <section className="public-section public-closing"><p>{content.closing.message}</p>
        {content.closing.signature && <strong>{content.closing.signature}</strong>}</section>}

      {invitation.rsvp_enabled && <RsvpForm slug={invitation.slug} />}
      <footer className="public-footer"><span>Terima kasih telah menjadi bagian dari momen ini.</span><span>GOODNOONE</span></footer>
    </article>
  </main>;
}

function RsvpForm({ slug }: { slug: string }) {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [attendance, setAttendance] = useState<"attending" | "not_attending" | "maybe">("attending");
  const [guestCount, setGuestCount] = useState("1");
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [success, setSuccess] = useState("");
  const [pending, setPending] = useState(false);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault(); setError(""); setSuccess(""); setPending(true);
    const { error: submitError } = await createClient().rpc("submit_invitation_rsvp", {
      p_slug: slug,
      p_guest_name: name.trim(),
      p_guest_email: email.trim().toLowerCase(),
      p_attendance: attendance,
      p_guest_count: attendance === "not_attending" ? 0 : Number(guestCount),
      p_message: message.trim() || null,
    });
    if (submitError) {
      setError(submitError.code === "23505"
        ? "Email ini sudah mengirim konfirmasi untuk undangan ini."
        : submitError.code === "42501"
          ? "Konfirmasi kehadiran sedang tidak tersedia."
          : "Konfirmasi belum dapat dikirim. Periksa data lalu coba lagi.");
    } else {
      setSuccess("Konfirmasi kehadiran berhasil dikirim. Terima kasih.");
      setName(""); setEmail(""); setMessage("");
    }
    setPending(false);
  }

  return <section className="public-section public-rsvp">
    <p className="eyebrow">KONFIRMASI KEHADIRAN</p><h2>Apakah Anda dapat hadir?</h2>
    {success ? <p className="public-rsvp-success" role="status">{success}</p> : <form className="public-rsvp-form" onSubmit={submit}>
      <label htmlFor="rsvp-name">Nama lengkap</label><input id="rsvp-name" value={name} onChange={(e) => setName(e.target.value)} minLength={2} maxLength={120} required />
      <label htmlFor="rsvp-email">Email</label><input id="rsvp-email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} maxLength={254} required />
      <label htmlFor="rsvp-attendance">Konfirmasi</label><select id="rsvp-attendance" value={attendance} onChange={(e) => setAttendance(e.target.value as typeof attendance)}>
        <option value="attending">Saya akan hadir</option><option value="maybe">Belum pasti</option><option value="not_attending">Saya tidak dapat hadir</option>
      </select>
      {attendance !== "not_attending" && <><label htmlFor="rsvp-count">Jumlah orang</label><select id="rsvp-count" value={guestCount} onChange={(e) => setGuestCount(e.target.value)}>{Array.from({ length: 10 }, (_, index) => <option key={index + 1} value={String(index + 1)}>{index + 1} orang</option>)}</select></>}
      <label htmlFor="rsvp-message">Pesan (opsional)</label><textarea id="rsvp-message" value={message} onChange={(e) => setMessage(e.target.value)} maxLength={1000} rows={3} />
      {error && <p className="form-message error" role="alert">{error}</p>}
      <button className="primary-button" type="submit" disabled={pending}>{pending ? "Mengirim..." : "Kirim konfirmasi"}</button>
      <p className="field-note">Satu konfirmasi untuk setiap alamat email pada undangan ini.</p>
    </form>}
  </section>;
}
