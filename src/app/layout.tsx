import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "GOODNOONE",
  description: "Platform undangan digital untuk berbagai jenis acara.",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="id"><body>{children}</body></html>;
}
