"use client";

import Link from "next/link";
import { useState, useSyncExternalStore } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

type Props = { mode: "login" | "register" };

function slugify(value: string) {
  const slug = value.normalize("NFKD").replace(/[\\u0300-\\u036f]/g, "").toLowerCase()
    .replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 64).replace(/-+$/g, "");
  return slug.length >= 3 ? slug : "workspace-baru";
}

export function AuthForm({ mode }: Props) {
  const isRegister = mode === "register";
  const router = useRouter();
  const search = useSyncExternalStore((callback) => { window.addEventListener("popstate", callback); return () => window.removeEventListener("popstate", callback); }, () => window.location.search, () => "");
  const errorCode = new URLSearchParams(search).get("error");
  const notice = errorCode === "confirmation" ? "Tautan konfirmasi tidak valid atau sudah kedaluwarsa. Silakan masuk kembali atau daftar ulang." : errorCode === "workspace" ? "Akun berhasil dikonfirmasi, tetapi workspace belum siap. Masuk untuk mencoba menyiapkannya kembali." : "";
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [fullName, setFullName] = useState("");
  const [workspaceName, setWorkspaceName] = useState("");
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [pending, setPending] = useState(false);

  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const value = params.get("error");
    if (value === "confirmation") setNotice("Tautan konfirmasi tidak valid atau sudah kedaluwarsa. Silakan masuk kembali atau daftar ulang.");
    if (value === "workspace") setNotice("Akun berhasil dikonfirmasi, tetapi workspace belum siap. Masuk untuk mencoba menyiapkannya kembali.");
  }, []);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    setMessage("");
    setPending(true);
    const supabase = createClient();
    const basePath = process.env.NEXT_PUBLIC_BASE_PATH ?? "";
    try {
      if (isRegister) {
        if (fullName.trim().length < 2 || workspaceName.trim().length < 2) {
          setError("Nama dan nama workspace minimal 2 karakter.");
          return;
        }
        const callback = new URL(`${window.location.origin}${basePath}/auth/callback/`);
        callback.searchParams.set("workspace", workspaceName.trim());
        callback.searchParams.set("slug", slugify(workspaceName));
        callback.searchParams.set("name", fullName.trim());
        const { data, error: signUpError } = await supabase.auth.signUp({
          email: email.trim().toLowerCase(),
          password,
          options: { emailRedirectTo: callback.toString() },
        });
        if (signUpError) throw signUpError;
        if (!data.user) throw new Error("Pendaftaran belum dapat diproses. Coba lagi.");
        if (data.session) {
          const { error: bootstrapError } = await supabase.rpc("bootstrap_default_workspace", {
            p_name: workspaceName.trim(), p_slug: slugify(workspaceName),
          });
          if (bootstrapError) throw new Error("Akun berhasil dibuat, tetapi workspace belum siap. Masuk kembali untuk mencoba lagi.");
          const { error: profileError } = await supabase.from("profiles")
            .update({ display_name: fullName.trim() }).eq("id", data.user.id);
          if (profileError) throw new Error("Workspace berhasil dibuat, tetapi profil belum lengkap. Anda tetap dapat masuk.");
          router.push("/app/");
          return;
        }
        setMessage("Akun berhasil didaftarkan. Periksa email untuk mengonfirmasi akun sebelum masuk.");
      } else {
        const { data, error: signInError } = await supabase.auth.signInWithPassword({
          email: email.trim().toLowerCase(), password,
        });
        if (signInError) throw new Error("Email atau kata sandi tidak sesuai.");
        if (!data.user) throw new Error("Sesi masuk tidak berhasil dibuat.");
        const { error: bootstrapError } = await supabase.rpc("bootstrap_default_workspace", {
          p_name: "Workspace", p_slug: `workspace-${data.user.id.slice(0, 8)}`,
        });
        if (bootstrapError) throw new Error("Login berhasil, tetapi workspace belum siap. Coba masuk kembali.");
        router.push("/app/");
        return;
      }
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Proses autentikasi gagal. Silakan coba lagi.");
    } finally {
      setPending(false);
    }
  }

  return (
    <main className="auth-shell">
      <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
      <section className="auth-panel">
        <p className="eyebrow">{isRegister ? "MULAI MEMBANGUN" : "SELAMAT DATANG KEMBALI"}</p>
        <h1>{isRegister ? "Buat akun." : "Masuk ke akun."}</h1>
        <p className="auth-description">
          {isRegister ? "Satu akun untuk mengelola seluruh undangan dan acara Anda." : "Lanjutkan mengelola workspace dan undangan Anda."}
        </p>
        {notice && <p className="form-message error" role="alert">{notice}</p>}
        <form className="auth-form" onSubmit={submit}>
          {isRegister && <>
            <label htmlFor="fullName">Nama lengkap</label>
            <input id="fullName" value={fullName} onChange={(e) => setFullName(e.target.value)} minLength={2} maxLength={120} autoComplete="name" required />
            <label htmlFor="workspaceName">Nama workspace</label>
            <input id="workspaceName" value={workspaceName} onChange={(e) => setWorkspaceName(e.target.value)} minLength={2} maxLength={120} placeholder="Contoh: Acara Keluarga" required />
            <p className="field-note">Workspace adalah ruang kerja utama untuk undangan Anda.</p>
          </>}
          <label htmlFor="email">Email</label>
          <input id="email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" required />
          <label htmlFor="password">Kata sandi</label>
          <input id="password" type="password" value={password} onChange={(e) => setPassword(e.target.value)} minLength={isRegister ? 8 : undefined} autoComplete={isRegister ? "new-password" : "current-password"} required />
          {error && <p className="form-message error" role="alert">{error}</p>}
          {message && <p className="form-message success" role="status">{message}</p>}
          <button className="primary-button" type="submit" disabled={pending}>{pending ? "Memproses..." : isRegister ? "Buat akun" : "Masuk"}</button>
        </form>
        <p className="auth-switch">{isRegister ? "Sudah memiliki akun?" : "Belum memiliki akun?"}{" "}
          <Link href={isRegister ? "/login/" : "/register/"}>{isRegister ? "Masuk" : "Daftar"}</Link>
        </p>
      </section>
      <p className="auth-footnote">GOODNOONE · DIGITAL INVITATION PLATFORM</p>
    </main>
  );
}
