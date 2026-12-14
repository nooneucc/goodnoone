import { AuthForm } from "@/components/auth-form";

export const metadata = { title: "Masuk — GOODNOONE" };

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string }>;
}) {
  const { error } = await searchParams;
  return <AuthForm mode="login" notice={error} />;
}
