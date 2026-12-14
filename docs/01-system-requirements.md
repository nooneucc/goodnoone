# GOODNOONE — Spesifikasi Kebutuhan Sistem

- Status: Draft baseline Tahap 1
- Versi: 1.0
- Produk: SaaS undangan digital multi-acara
- Editor: template-based
- Stack target: Next.js, Supabase PostgreSQL/Auth/Storage, Vercel
- Pembayaran: Midtrans pada fase komersial; tidak menjadi ketergantungan MVP

## 1. Tujuan produk

GOODNOONE memungkinkan pengguna membuat, mengelola, menerbitkan, dan membagikan undangan digital untuk berbagai jenis acara melalui satu akun. Tamu dapat membuka undangan publik dan mengirim RSVP sesuai konfigurasi undangan.

## 2. Sasaran MVP

MVP dianggap memenuhi tujuan ketika:
1. Pengguna dapat mendaftar, login, memulihkan akses, dan memiliki workspace.
2. Pengguna dapat memilih kategori acara dan template aktif.
3. Pengguna dapat membuat undangan sebagai draft.
4. Pengguna dapat mengubah data undangan melalui field/section yang ditentukan template.
5. Perubahan tersimpan dan dapat dipulihkan melalui versi.
6. Sistem memvalidasi undangan sebelum publikasi.
7. Pengguna dapat menerbitkan, memperbarui, dan menarik undangan.
8. Halaman publik hanya menampilkan data yang memang boleh dilihat publik.
9. Tamu dapat mengirim RSVP dan pemilik dapat melihat rekapnya.
10. Operasi penting tercatat dan kegagalan proses dapat ditelusuri.

## 3. Aktor dan hak akses

| Aktor | Hak utama |
|---|---|
| Visitor | Melihat undangan yang published; mengirim RSVP melalui endpoint publik yang dibatasi |
| User | Mengelola profil, workspace miliknya, undangan, tamu, dan RSVP sesuai hak |
| Workspace owner | Mengelola workspace, anggota, dan seluruh resource workspace |
| Workspace admin | Mengelola resource sesuai izin; tidak otomatis mengubah kepemilikan |
| Workspace member | Akses terbatas sesuai role/permission |
| Platform admin | Operasi dukungan dan moderasi melalui jalur admin terkontrol; bukan akses client umum |
| System job | Menjalankan pekerjaan terjadwal dengan kredensial server-side terbatas |

MVP menggunakan satu owner per workspace dan belum mengaktifkan UI kolaborasi. Skema membership dan role tetap disiapkan agar kolaborasi dapat diaktifkan kemudian.

## 4. Kebutuhan fungsional

### Identity dan workspace
- FR-001: registrasi dan login menggunakan Supabase Auth.
- FR-002: pembuatan profile dan workspace awal harus aman terhadap retry/duplikasi.
- FR-003: user hanya dapat mengakses workspace tempat ia menjadi anggota.
- FR-004: role dan permission diperiksa di server/database, bukan dari data client yang dapat diubah.

### Kategori dan template
- FR-010: kategori acara dikelola sebagai data, bukan hard-coded pada setiap layar.
- FR-011: template memiliki status draft/active/archived dan versi immutable.
- FR-012: template memiliki schema field/section, konfigurasi default, dan aturan validasi.
- FR-013: template yang tidak aktif tidak dapat dipilih untuk undangan baru.
- FR-014: undangan menyimpan referensi versi template yang digunakan.

### Undangan dan editor
- FR-020: user dapat membuat undangan dalam status draft.
- FR-021: pembuatan undangan menyalin konfigurasi default template ke snapshot data undangan.
- FR-022: editor hanya menerima field yang diizinkan schema template.
- FR-023: perubahan disimpan melalui validasi server dan dapat menghasilkan versi.
- FR-024: sistem menyediakan preview berdasarkan data undangan tersimpan.
- FR-025: data draft tidak boleh tampil pada halaman publik.

### Publikasi
- FR-030: publikasi hanya dapat dilakukan oleh user berizin.
- FR-031: publikasi memerlukan hasil validasi yang lulus dan persetujuan eksplisit.
- FR-032: slug unik; owner boleh menggantinya setelah publikasi melalui aksi eksplisit.
- FR-036: slug lama disimpan sebagai alias dan diarahkan ke slug terbaru selama undangan aktif; alias tidak boleh dipakai undangan lain.
- FR-033: halaman publik membaca snapshot publik yang telah dipublikasikan, bukan data privat langsung.
- FR-034: pemilik dapat memperbarui atau menarik publikasi.
- FR-035: perubahan draft tidak otomatis mengubah publikasi aktif sampai pemilik menerbitkan versi baru.

### Tamu dan RSVP
- FR-040: pemilik dapat membuat, mengubah, dan mengimpor daftar tamu.
- FR-041: endpoint publik hanya menerima data RSVP yang diizinkan.
- FR-042: RSVP divalidasi, dibatasi lajunya, dan dilindungi dari duplikasi sesuai mode undangan.
- FR-044: setiap undangan memilih satu mode RSVP: public, guest_list, atau access_code; mode guest_list memverifikasi tamu/token dan access_code memverifikasi kode akses.
- FR-045: satu undangan memiliki satu acara utama dengan beberapa sesi/jadwal opsional.
- FR-046: owner dapat meminta penghapusan undangan/workspace; resource masuk soft-delete dan purge data operasional maksimal 30 hari.
- FR-043: pemilik dapat melihat rekap RSVP; visitor tidak dapat membaca daftar tamu atau RSVP orang lain.

### Media
- FR-050: file disimpan di Supabase Storage.
- FR-051: metadata file dicatat dan dikaitkan dengan workspace/undangan.
- FR-052: tipe, ukuran, dan kepemilikan file divalidasi.
- FR-053: file privat tidak boleh menjadi publik hanya karena mengetahui path.

### Otomatisasi dan audit
- FR-060: job memiliki status, jadwal, jumlah percobaan, dan error terakhir.
- FR-061: job dapat di-retry dengan backoff dan idempotency key.
- FR-062: aksi sensitif dicatat di audit log.
- FR-063: job gagal harus terlihat untuk pemantauan dan tindakan ulang.

### Komersial (di luar MVP awal)
- FR-070: paket dan hak akses fitur dipisahkan dari provider pembayaran.
- FR-071: pembayaran hanya dapat dikonfirmasi dari verifikasi server-side/webhook.
- FR-072: webhook diproses idempotent.
- FR-073: Midtrans diintegrasikan setelah status akun merchant dan kredensial siap.

## 5. Kebutuhan nonfungsional

- NFR-001 Security: RLS aktif untuk tabel yang terekspos; akses berbasis workspace.
- NFR-002 Secrets: service-role key, database password, dan Midtrans secret hanya server-side.
- NFR-003 Privacy: data tamu, kontak, dan RSVP tidak tersedia melalui endpoint publik umum.
- NFR-004 Integrity: foreign key, unique constraints, check constraints, dan transaksi untuk operasi kritis.
- NFR-005 Reliability: job idempotent, retry terukur, dan error tercatat.
- NFR-006 Performance: pagination untuk daftar besar; indeks pada foreign key, slug, status, dan kolom pencarian.
- NFR-007 Maintainability: perubahan schema melalui migration versioned di Git.
- NFR-008 Observability: log terstruktur tanpa token, secret, atau data pribadi yang tidak perlu.
- NFR-009 Accessibility: UI fase berikutnya harus keyboard accessible dan memiliki label yang benar.
- NFR-010 Portability: tidak mengikat hak akses produk pada Midtrans; provider dapat diganti.

## 6. Aturan bisnis utama

1. Setiap resource privat dimiliki oleh workspace.
2. Undangan selalu memiliki satu versi template sumber yang eksplisit.
3. Perubahan template tidak mengubah undangan yang sudah dibuat.
4. Draft, status publikasi, status acara, dan status pembayaran adalah domain terpisah.
5. Status publikasi: draft, ready, published, unpublished, archived.
6. Status acara: upcoming, ongoing, completed, cancelled; dapat dihitung dari waktu acara kecuali cancelled.
7. Status pembayaran tidak dipakai untuk mengendalikan status publikasi secara langsung.
8. Slug aktif dan alias slug harus unik secara global. Penggantian slug dilakukan eksplisit; slug lama diarahkan ke slug terbaru.
9. RSVP tidak memberi visitor hak membaca data tamu atau RSVP orang lain; mode RSVP adalah public, guest_list, atau access_code.
10. Satu undangan mewakili satu acara utama dan dapat memiliki beberapa sesi/jadwal.
11. Data tamu/RSVP dipertahankan selama undangan/workspace aktif. Penghapusan oleh owner memulai soft-delete dan purge data operasional maksimal 30 hari; tanggal acara tidak memicu penghapusan otomatis.
12. Semua transisi status yang penting harus melalui service/use case tervalidasi.

## 7. Batas MVP

Termasuk: identity, workspace, kategori, template, invitation, editor berbasis schema, preview, publishing, guest, RSVP, media, audit dasar, dan job dasar.

Tidak termasuk pada MVP awal: editor freeform seperti Canva, marketplace template publik, multi-provider payment aktif, subscription billing kompleks, aplikasi mobile native, microservices, dan personalisasi domain pelanggan.

## 8. Kriteria penerimaan MVP

- Isolasi data antar workspace terbukti melalui tes.
- Draft tidak dapat diakses melalui URL publik.
- Template update tidak mengubah snapshot undangan lama.
- Slug aktif dan alias lama tidak dapat bentrok; perubahan slug mempertahankan redirect lama.
- Mode RSVP public, guest_list, dan access_code masing-masing memvalidasi akses dengan benar.
- Satu undangan dapat menyimpan beberapa sesi tanpa membuat acara utama kedua.
- Resource yang dihapus tidak dapat diakses dan dipurge dari data operasional maksimal 30 hari.
- RSVP tidak dapat membaca atau mengubah data RSVP lain tanpa otorisasi.
- Permintaan berulang tidak menggandakan operasi kritis.
- Migration dapat dijalankan dari database kosong.
- Build dan test suite lulus sebelum deployment production.
