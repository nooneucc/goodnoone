"use server";

import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { bootstrapDefaultWorkspace } from "@/lib/identity/bootstrap";

export type AuthState = {
  error?: string;
  message?: string;
};

function value(formData: FormData, key: string) {
  return String(formData.get(key) ?? "").trim();
}

function workspaceSlug(name: string) {
  const slug = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 64)
    .replace(/-+$/g, "");
  return slug.length >= 3 ? slug : "workspace-baru";
}

async function callbackOrigin(): Promise<string> {
  if (process.env.NEXT_PUBLIC_SITE_URL) {
    return process.env.NEXT_PUBLIC_SITE_URL.replace(/\/$/, "");
  }
  if (process.env.VERCEL_ENV === "production" && process.env.VERCEL_PROJECT_PRODUCTION_URL) {
    return `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}`;
  }
  const vercelUrl = process.env.NEXT_PUBLIC_VERCEL_URL ?? process.env.VERCEL_URL;
  if (vercelUrl) return `https://${vercelUrl}`;

  const requestHeaders = await headers();
  const host = requestHeaders.get("x-forwarded-host") ?? requestHeaders.get("host");
  const protocol = requestHeaders.get("x-forwarded-proto") ?? "https";
  if (!host) throw new Error("Alamat aplikasi belum dapat ditentukan.");
  return `${protocol}://${host}`;
}

export async function signUp(_previous: AuthState, formData: FormData): Promise<AuthState> {
  const fullName = value(formData, "fullName");
  const workspaceName = value(formData, "workspaceName");
  const email = value(formData, "email").toLowerCase();
  const password = String(formData.get("password") ?? "");

  if (fullName.length < 2 || fullName.length > 120) return { error: "Nama harus terdiri dari 2–120 karakter." };
  if (workspaceName.length < 2 || workspaceName.length > 120) return { error: "Nama workspace harus terdiri dari 2–120 karakter." };
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return { error: "Format email tidak valid." };
  if (password.length < 8) return { error: "Kata sandi minimal 8 karakter." };

  let supabase;
  try {
    supabase = await createClient();
  } catch (error) {
    console.error("[auth:signup] Supabase client initialization failed", error);
    return { error: "Koneksi Supabase belum siap. Periksa URL dan publishable key pada konfigurasi aplikasi." };
  }

  let origin: string;
  try {
    origin = await callbackOrigin();
  } catch (error) {
    console.error("[auth:signup] callback URL resolution failed", error);
    return { error: "Alamat callback pendaftaran belum dapat ditentukan. Periksa URL aplikasi di konfigurasi deployment." };
  }

  const slug = workspaceSlug(workspaceName);
  const callback = new URL("/auth/callback", origin);
  callback.searchParams.set("workspace", workspaceName);
  callback.searchParams.set("slug", slug);
  callback.searchParams.set("name", fullName);

  let data;
  let authError;
  try {
    const result = await supabase.auth.signUp({
      email,
      password,
      options: { emailRedirectTo: callback.toString() },
    });
    data = result.data;
    authError = result.error;
  } catch (error) {
    console.error("[auth:signup] Supabase Auth request failed", error);
    return { error: "Tidak dapat menghubungi layanan pendaftaran Supabase. Coba lagi beberapa saat." };
  }

  if (authError) return { error: authError.message };
  if (!data.user) return { error: "Supabase tidak mengembalikan data akun. Coba lagi." };

  if (!data.session) {
    return { message: "Akun berhasil didaftarkan. Periksa email untuk mengonfirmasi akun sebelum masuk." };
  }

  try {
    await bootstrapDefaultWorkspace(supabase, data.user.id, workspaceName, slug, fullName);
  } catch (error) {
    console.error("[auth:signup] account created but workspace bootstrap failed", error);
    return {
      error: "Akun berhasil dibuat, tetapi workspace belum siap. Silakan masuk; sistem akan mencoba menyiapkannya kembali.",
    };
  }

  redirect("/app");
}

export async function signIn(_previous: AuthState, formData: FormData): Promise<AuthState> {
  const email = value(formData, "email").toLowerCase();
  const password = String(formData.get("password") ?? "");

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !password) {
    return { error: "Masukkan email dan kata sandi yang valid." };
  }

  try {
    const supabase = await createClient();
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) return { error: "Email atau kata sandi tidak sesuai." };
    if (!data.user) return { error: "Sesi masuk tidak berhasil dibuat." };

    await bootstrapDefaultWorkspace(
      supabase,
      data.user.id,
      "Workspace",
      `workspace-${data.user.id.slice(0, 8)}`,
    );
  } catch {
    return { error: "Tidak dapat menyelesaikan proses masuk. Coba lagi beberapa saat." };
  }

  redirect("/app");
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/login");
}
