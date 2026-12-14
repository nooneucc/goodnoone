import Link from "next/link";

export default function HomePage() {
  return (
    <main className="shell landing-shell">
      <header className="landing-header">
        <Link className="brand" href="/">GOODNOONE<span>®</span></Link>
        <nav aria-label="Navigasi akun">
          <Link href="/login">Masuk</Link>
          <Link className="nav-cta" href="/register">Buat akun</Link>
        </nav>
      </header>
      <section className="landing-hero">
        <p className="eyebrow">DIGITAL INVITATION PLATFORM</p>
        <h1>Semua acara.<br />Satu ruang kerja.</h1>
        <p className="description">Kelola undangan digital untuk berbagai jenis acara dalam satu workspace. Fondasi akun dan workspace GOODNOONE kini sudah terhubung.</p>
        <Link className="primary-link" href="/register">Mulai sekarang <span aria-hidden="true">↗</span></Link>
      </section>
      <footer className="landing-footer">GOODNOONE · PLATFORM FOUNDATION</footer>
    </main>
  );
}
