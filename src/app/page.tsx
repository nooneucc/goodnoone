export default function HomePage() {
  return (
    <main className="shell">
      <p className="eyebrow">GOODNOONE / FOUNDATION</p>
      <h1>Pondasi aplikasi sudah tersedia.</h1>
      <p className="description">Kerangka Next.js dan TypeScript telah disiapkan. Modul produk akan dibangun bertahap setelah konfigurasi lingkungan dan database diverifikasi.</p>
      <ul className="status-list" aria-label="Status pondasi">
        <li><span>Application</span><strong>Next.js + TypeScript</strong></li>
        <li><span>Database &amp; Auth</span><strong>Supabase — menunggu konfigurasi</strong></li>
        <li><span>Hosting</span><strong>Vercel</strong></li>
        <li><span>Product modules</span><strong>Belum diaktifkan</strong></li>
      </ul>
    </main>
  );
}
