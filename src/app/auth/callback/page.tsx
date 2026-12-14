"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

export default function AuthCallbackPage() {
  const router = useRouter();
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    async function complete() {
      const params = new URLSearchParams(window.location.search);
      const authError = params.get("error_description") ?? params.get("error");
      if (authError) throw new Error("Tautan konfirmasi tidak valid atau sudah kedaluwarsa.");
      const code = params.get("code");
      if (!code) throw new Error("Kode konfirmasi tidak ditemukan. Silakan masuk atau daftar ulang.");
      const supabase = createClient();
      const { error: exchangeError } = await supabase.auth.exchangeCodeForSession(code);
      if (exchangeError) throw new Error("Konfirmasi gagal atau tautan sudah pernah digunakan.");
      const { data: { user }, error: userError } = await supabase.auth.getUser();
      if (userError || !user) throw new Error("Sesi pengguna tidak dapat diverifikasi.");
      const metadata = user.user_metadata ?? {};
      const workspace = String(metadata.workspace_name ?? params.get("workspace") ?? "Workspace").trim().slice(0, 120);
      const slugValue = String(metadata.workspace_slug ?? params.get("slug") ?? "").toLowerCase();
      const slug = /^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(slugValue) ? slugValue : `workspace-${user.id.slice(0, 8)}`;
      const { error: bootstrapError } = await supabase.rpc("bootstrap_default_workspace", {
        p_name: workspace.length >= 2 ? workspace : "Workspace", p_slug: slug,
      });
      if (bootstrapError) throw new Error("Akun berhasil dikonfirmasi, tetapi workspace belum siap. Masuk untuk mencoba kembali.");
      const displayName = String(metadata.full_name ?? params.get("name") ?? "").trim().slice(0, 120);
      if (displayName.length >= 2) {
        const { error: profileError } = await supabase.from("profiles").update({ display_name: displayName }).eq("id", user.id);
        if (profileError) throw new Error("Akun dan workspace sudah aktif, tetapi nama profil belum tersimpan.");
      }
      if (active) router.replace("/app/");
    }
    complete().catch((cause) => { if (active) setError(cause instanceof Error ? cause.message : "Konfirmasi gagal."); });
    return () => { active = false; };
  }, [router]);

  return <main className="auth-shell">
    <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
    <section className="auth-panel">
      <p className="eyebrow">VERIFIKASI AKUN</p>
      <h1>{error ? "Belum selesai." : "Sebentar."}</h1>
      <p className="auth-description">{error || "Memverifikasi tautan konfirmasi..."}</p>
      {error && <Link className="primary-link" href="/login/">Kembali ke login</Link>}
    </section>
  </main>;
}
