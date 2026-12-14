"use client";

import Link from "next/link";
import { useActionState } from "react";
import { signIn, signUp, type AuthState } from "@/app/auth/actions";

type Props = { mode: "login" | "register"; notice?: string };

const initialState: AuthState = {};

export function AuthForm({ mode, notice }: Props) {
  const action = mode === "register" ? signUp : signIn;
  const [state, formAction, pending] = useActionState(action, initialState);
  const isRegister = mode === "register";
  const noticeText = notice === "confirmation"
    ? "Tautan konfirmasi tidak valid atau sudah kedaluwarsa. Silakan masuk kembali atau daftar ulang."
    : notice === "workspace"
      ? "Konfirmasi akun berhasil, tetapi workspace belum dapat disiapkan. Silakan masuk untuk mencoba kembali."
      : undefined;

  return (
    <main className="auth-shell">
      <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
      <section className="auth-panel">
        <p className="eyebrow">{isRegister ? "MULAI MEMBANGUN" : "SELAMAT DATANG KEMBALI"}</p>
        <h1>{isRegister ? "Buat akun." : "Masuk ke akun."}</h1>
        <p className="auth-description">
          {isRegister
            ? "Satu akun untuk mengelola seluruh undangan dan acara Anda."
            : "Lanjutkan mengelola workspace dan undangan Anda."}
        </p>

        {noticeText && <p className="form-message error" role="alert">{noticeText}</p>}

        <form action={formAction} className="auth-form">
          {isRegister && (
            <>
              <label htmlFor="fullName">Nama lengkap</label>
              <input id="fullName" name="fullName" type="text" minLength={2} maxLength={120} autoComplete="name" required />

              <label htmlFor="workspaceName">Nama workspace</label>
              <input id="workspaceName" name="workspaceName" type="text" minLength={2} maxLength={120} placeholder="Contoh: Acara Keluarga" required />
              <p className="field-note">Workspace adalah ruang kerja utama untuk undangan Anda.</p>
            </>
          )}

          <label htmlFor="email">Email</label>
          <input id="email" name="email" type="email" autoComplete="email" required />

          <label htmlFor="password">Kata sandi</label>
          <input id="password" name="password" type="password" minLength={isRegister ? 8 : undefined} autoComplete={isRegister ? "new-password" : "current-password"} required />

          {state.error && <p className="form-message error" role="alert">{state.error}</p>}
          {state.message && <p className="form-message success" role="status">{state.message}</p>}

          <button className="primary-button" type="submit" disabled={pending}>
            {pending ? "Memproses..." : isRegister ? "Buat akun" : "Masuk"}
          </button>
        </form>

        <p className="auth-switch">
          {isRegister ? "Sudah memiliki akun?" : "Belum memiliki akun?"}{" "}
          <Link href={isRegister ? "/login" : "/register"}>{isRegister ? "Masuk" : "Daftar"}</Link>
        </p>
      </section>
      <p className="auth-footnote">GOODNOONE · DIGITAL INVITATION PLATFORM</p>
    </main>
  );
}
