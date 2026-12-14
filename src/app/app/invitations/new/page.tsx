import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { NewInvitationForm } from "@/components/new-invitation-form";

export const dynamic = "force-dynamic";
export const metadata = { title: "Buat Undangan — GOODNOONE" };

export default async function NewInvitationPage() {
  const supabase = await createClient();
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) redirect("/login");

  const { data: workspace } = await supabase
    .from("workspaces")
    .select("id, name")
    .eq("owner_user_id", user.id)
    .eq("is_default", true)
    .maybeSingle();
  if (!workspace) notFound();

  const [{ data: eventTypes, error: eventError }, { data: templates, error: templateError }] = await Promise.all([
    supabase.from("event_types").select("id, code, name").order("sort_order"),
    supabase.from("templates").select("id, event_type_id, name, current_version_id").eq("status", "active").order("sort_order"),
  ]);

  if (eventError || templateError) {
    return <main className="dashboard-shell"><p>Data kategori atau template belum dapat dimuat.</p><Link href="/app">Kembali ke workspace</Link></main>;
  }

  const templateCandidates = (templates ?? []).filter((item) => item.current_version_id);
  const versionIds = templateCandidates.map((item) => item.current_version_id as string);
  const { data: publishedVersions } = versionIds.length
    ? await supabase.from("template_versions").select("id").in("id", versionIds).not("published_at", "is", null)
    : { data: [] as { id: string }[] };
  const publishedIds = new Set((publishedVersions ?? []).map((item) => item.id));
  const availableTemplates = templateCandidates
    .filter((item) => publishedIds.has(item.current_version_id as string))
    .map((item) => ({
      id: item.id,
      event_type_id: item.event_type_id,
      name: item.name,
      current_version_id: item.current_version_id as string,
    }));

  return (
    <main className="dashboard-shell">
      <header className="dashboard-header">
        <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
        <Link className="text-button" href="/app">Kembali ke workspace</Link>
      </header>
      <section className="dashboard-intro compact-intro">
        <p className="eyebrow">UNDANGAN / DRAFT BARU</p>
        <h1>Buat undangan.</h1>
        <p className="auth-description">Pilih kategori acara dan template terbit untuk membuat draft pertama.</p>
      </section>
      <section className="workspace-panel form-panel">
        <p className="eyebrow">WORKSPACE / {workspace.name.toUpperCase()}</p>
        {availableTemplates.length ? (
          <NewInvitationForm workspaceId={workspace.id} eventTypes={eventTypes ?? []} templates={availableTemplates} />
        ) : (
          <div><p>Belum ada template aktif yang dapat digunakan. Katalog template perlu diisi dan diterbitkan terlebih dahulu.</p><Link href="/app">Kembali</Link></div>
        )}
      </section>
    </main>
  );
}
