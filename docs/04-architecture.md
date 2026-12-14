# GOODNOONE — Dokumen Arsitektur Sistem

- Status: Baseline arsitektur Tahap 1
- Versi: 1.0
- Model: SaaS multi-tenant berbasis workspace
- Produk: undangan digital multi-acara
- Editor: template-based
- Infrastruktur: serverless; tanpa VPS

## 1. Ringkasan keputusan

| Area | Keputusan |
|---|---|
| Application | Next.js + TypeScript |
| Architecture style | Modular monolith |
| Runtime/hosting | Vercel |
| Database | Supabase PostgreSQL |
| Authentication | Supabase Auth |
| File storage | Supabase Storage |
| Source control | GitHub |
| API | Next.js Route Handlers, /api/v1 |
| Validation | Schema validation di server |
| Jobs | PostgreSQL job table + scheduled worker untuk MVP |
| Payment | Adapter provider; Midtrans fase komersial |
| UI | Ditunda sampai domain dan core flow stabil |

## 2. Konteks sistem

Pengguna mengakses aplikasi melalui browser. Next.js menangani halaman aplikasi dan API. Server memvalidasi sesi, membership workspace, input, dan business rules. Supabase menyediakan PostgreSQL, Auth, dan Storage. Vercel menjalankan aplikasi dan scheduled invocations. Halaman undangan publik mengambil proyeksi data yang telah dipublikasikan dan tidak membaca tabel privat secara langsung.

## 3. Diagram komponen

```mermaid
flowchart TD
  U[User Browser] --> V[Vercel: Next.js]
  G[Guest Browser] --> P[Public Invitation Routes]
  P --> V
  V --> A[Application Modules]
  A --> AUTH[Supabase Auth]
  A --> DB[(Supabase PostgreSQL)]
  A --> ST[Supabase Storage]
  CR[Vercel Cron / Scheduled Worker] --> JOB[Automation Worker]
  JOB --> DB
  JOB --> N[Notification Adapter]
  BILL[Billing Module - Later] --> PAY[Midtrans Adapter - Later]
  PAY --> WH[Verified Webhook Route]
  WH --> DB
```

## 4. Pola arsitektur aplikasi

Gunakan modular monolith: satu deployment aplikasi dengan modul domain yang memiliki batas tanggung jawab. Tidak ada microservices pada tahap awal.

Lapisan:
1. Presentation/HTTP: Next.js pages, layouts, Route Handlers.
2. Application: use cases dan orchestration.
3. Domain: entity, rules, state transitions, policies.
4. Infrastructure: Supabase repositories, Storage adapter, notification/payment adapters.

Route Handler tidak boleh menjadi tempat seluruh business logic. Domain module tidak boleh bergantung pada komponen UI.

## 5. Multi-tenancy dan ownership

Workspace adalah batas isolasi data. Tabel bisnis privat memiliki workspace_id langsung atau dapat diturunkan secara aman melalui relasi. Setiap operasi:
1. Memvalidasi user session.
2. Memastikan membership aktif.
3. Memeriksa role/permission untuk aksi tersebut.
4. Menjalankan query yang dibatasi workspace.
5. Tetap dilindungi RLS di database.

Jangan menggunakan user_metadata sebagai sumber otorisasi. Jangan mengirim service_role key ke browser. Bila server menggunakan service role untuk operasi khusus, lakukan authorization eksplisit sebelum query dan batasi penggunaan pada service yang sempit.

## 6. Template dan snapshot data

Template memiliki versi immutable. Ketika undangan dibuat:
- invitation.template_version_id menunjuk versi template yang dipilih.
- default_data_json disalin ke content awal undangan.
- schema versi tersebut digunakan untuk validasi dan rendering.
- pembaruan template membuat versi baru dan tidak mengubah undangan lama.

Perubahan konten undangan menghasilkan invitation_version. Publikasi menunjuk satu invitation_version tertentu. Halaman publik membaca versi tersebut sampai pemilik menerbitkan versi baru.

## 7. Pemisahan lifecycle

Tiga domain status tidak boleh digabung:
- publication_status: draft, ready, published, unpublished, archived.
- event_status: upcoming, ongoing, completed, cancelled.
- payment/order status: pending, paid, failed, expired, refunded.

Status acara dapat dihitung dari jadwal, kecuali pembatalan yang eksplisit. Status pembayaran tidak secara otomatis mengubah publikasi. Pada fase billing, entitlement menentukan apakah suatu aksi diperbolehkan.

## 8. Alur inti

### Bootstrap akun
Supabase Auth menciptakan user. Proses bootstrap server-side membuat profile dan workspace awal secara idempotent. Jika gagal, proses dapat diulang tanpa duplikasi.

### Membuat undangan
User memilih event type dan template version. Server memeriksa template aktif, membuat invitation draft, menyalin default content, dan mencatat versi awal.

### Mengedit
Editor mengirim perubahan dan expectedVersion. Server memeriksa workspace permission, schema template, validasi domain, dan optimistic concurrency. Server menyimpan versi baru secara atomik.

### Publikasi
User meminta publish. Server memeriksa kelengkapan, hak akses, slug, dan versi yang hendak diterbitkan. Server membuat publication record yang menunjuk invitation_version. Endpoint publik hanya menampilkan safe public projection.

### RSVP
Guest membuka publikasi aktif dan mengirim RSVP. Server memeriksa status publikasi, pengaturan RSVP, rate limit, input, dan deduplication. Data RSVP tidak diekspos ke visitor lain.

## 9. Security architecture

- RLS aktif untuk semua tabel yang dapat diakses client.
- Authorization berbasis workspace membership dan permission.
- Public routes memakai allowlist field, bukan SELECT semua kolom.
- Storage private by default; akses melalui signed URL/policy.
- Secrets hanya pada environment server-side.
- Validasi input dan file di server.
- Rate limiting untuk endpoint publik.
- Audit log untuk perubahan status dan operasi sensitif.
- Idempotency untuk bootstrap, publish, RSVP bila diperlukan, job, dan webhook.
- Security review migration dan Supabase advisors sebelum production.

Views yang dapat melewati RLS harus dihindari atau dikonfigurasi dengan security_invoker dan diuji. SECURITY DEFINER hanya digunakan jika benar-benar diperlukan, dengan search_path aman dan review.

## 10. Reliability dan automation

Untuk MVP, automation_jobs di PostgreSQL dapat menjadi antrean sederhana. Worker terjadwal mengambil job menggunakan claim/lock atomik. Retry memakai exponential backoff, batas attempts, dan dead-letter state failed. Semua handler job harus idempotent.

Gunakan Vercel Cron untuk memicu endpoint worker terproteksi sesuai batas runtime. Jika pekerjaan menjadi panjang/durable atau memerlukan orkestrasi kompleks, evaluasi workflow/queue khusus pada fase berikutnya. Jangan membangun sistem microservices atau queue eksternal sebelum kebutuhan terukur.

## 11. Deployment dan lingkungan

Lingkungan minimum:
- Local development.
- Preview deployment untuk branch/PR.
- Production.

Environment variables dipisah per environment. Variable publik hanya untuk nilai yang memang aman di browser (misalnya Supabase URL dan anon/publishable key). Service role, database password, webhook secret, dan Midtrans server key selalu private.

Alur deployment:
1. Developer push branch.
2. CI menjalankan lint, typecheck, unit tests, dan build.
3. Preview deployment dibuat untuk review.
4. Migration ditinjau dan diterapkan sesuai prosedur.
5. Merge ke main setelah review.
6. Production deployment.
7. Smoke test dan monitoring.

Migration database tidak boleh dijalankan otomatis dari setiap request aplikasi. Terapkan melalui pipeline/proses deployment terkendali dan backup sesuai risiko.

## 12. Observability dan backup

- Structured logs dengan request_id/correlation_id.
- Pantau error rate, latency, job failure, storage errors, dan webhook processing.
- Jangan log token, password, secret, atau payload pribadi penuh.
- Tetapkan backup/restore dan uji pemulihan sebelum peluncuran.
- Tentukan kebijakan retensi data dan penghapusan akun.
- Gunakan alert untuk kegagalan job berulang dan error production.

## 13. Struktur repository target

```text
goodnoone/
  src/
    app/
      api/v1/
    modules/
      identity/
      workspace/
      event-catalog/
      template/
      invitation/
      editor/
      publishing/
      guest/
      rsvp/
      media/
      automation/
      notification/
      billing/
      audit/
    lib/
    shared/
  supabase/
    migrations/
    tests/
  tests/
    unit/
    integration/
    e2e/
  docs/
    01-system-requirements.md
    02-database-specification.md
    03-api-and-module-contracts.md
    04-architecture.md
  package.json
```

Ini struktur target, bukan klaim bahwa aplikasi dan folder tersebut telah dibuat.

## 14. Keputusan yang harus diselesaikan sebelum Fase 2

1. Aturan RSVP: publik terbuka, kode akses, atau hanya daftar tamu.
2. Model acara: satu undangan memiliki satu acara utama atau banyak sesi/jadwal.
3. Slug: apakah dapat diganti setelah publikasi dan apakah slug lama diarahkan.
4. Workspace: apakah kolaborasi anggota aktif di MVP atau hanya struktur disiapkan.
5. Retensi: berapa lama data tamu/RSVP disimpan dan bagaimana penghapusan dilakukan.
6. Domain publik: subpath satu domain dahulu atau subdomain khusus.
7. Backup dan lingkungan staging: strategi yang tersedia sesuai paket Supabase/Vercel.

## 15. Definition of Done arsitektur

- Keputusan arsitektur tercatat dan konsisten dengan requirement.
- Database spec dan API contract tidak saling bertentangan.
- Threat model dasar dan ownership policy ditentukan.
- Migration plan dapat dimulai dari database kosong.
- Struktur modul dan tanggung jawab jelas.
- Rencana test, deployment, observability, dan backup tersedia.
- Semua keputusan terbuka di bagian 14 disetujui atau diberi default eksplisit sebelum coding inti.
