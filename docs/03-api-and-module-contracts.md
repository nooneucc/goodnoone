# GOODNOONE — Kontrak Modul dan API

- Status: Draft baseline v1
- API style: Next.js Route Handlers, JSON over HTTPS
- Prefix: /api/v1
- Auth: Supabase Auth session; server memvalidasi user dan membership
- Format error: konsisten dan tidak membocorkan detail internal

## 1. Aturan umum API

### Request
- Content-Type: application/json kecuali upload.
- ID resource menggunakan UUID.
- Semua input divalidasi di server (misalnya Zod atau validator setara).
- Operasi perubahan memerlukan autentikasi kecuali endpoint publik yang disebutkan.
- Endpoint workspace memerlukan workspace membership dan permission. Pada MVP hanya owner yang diaktifkan melalui UI; endpoint pengelolaan anggota belum menjadi bagian alur MVP.
- Gunakan pagination cursor/limit untuk daftar.
- Gunakan Idempotency-Key untuk operasi yang berisiko diulang.
- Jangan menerima role, owner_id, payment status, atau publication status sebagai otoritas dari client tanpa pemeriksaan policy/use case.

### Response sukses
```json
{
  "data": {},
  "meta": {
    "requestId": "uuid"
  }
}
```

### Response error
```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Data tidak valid.",
    "details": [],
    "requestId": "uuid"
  }
}
```

HTTP status: 400 input invalid, 401 unauthenticated, 403 forbidden, 404 not found, 409 conflict, 422 business rule failure, 429 rate limited, 500 unexpected error.

Jangan mengungkap apakah resource privat milik user lain ada atau tidak; 404 dapat digunakan untuk mencegah enumerasi.

## 2. Batas modul dan tanggung jawab

| Modul | Memiliki tanggung jawab | Tidak boleh |
|---|---|---|
| identity | sesi, profil, user identity | menentukan ownership dari input client |
| workspace | membership, role, permission | mengakses data lintas workspace tanpa policy |
| event-catalog | kategori acara | menyimpan konten undangan |
| template | template dan versi immutable | mengubah undangan existing otomatis |
| invitation | lifecycle dan content version | mengelola pembayaran provider |
| editor | validasi schema dan perubahan konten | menyimpan field yang tidak diizinkan |
| media | upload, metadata, storage policy | menerima file tanpa validasi |
| publishing | slug, publication snapshot, public projection | membuka tabel privat langsung |
| guest | daftar tamu | mempublikasikan kontak tamu |
| rsvp | submit dan rekap RSVP | memberi visitor akses baca daftar tamu |
| automation | jobs, retry, scheduler | menjalankan job tanpa idempotency |
| notification | adapter pengiriman dan log | menyimpan credential provider di database terbuka |
| billing | order, payment adapter, entitlements | mempercayai redirect browser sebagai bukti bayar |
| audit | catatan aksi penting | mencatat token, password, atau secret |

## 3. Endpoint MVP

### Identity dan workspace

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| GET | /api/v1/me | User | Profil dan identitas aktif |
| PATCH | /api/v1/me | User | Ubah field profil yang diizinkan |
| GET | /api/v1/workspaces | User | Workspace yang diikuti |
| GET | /api/v1/workspaces/:workspaceId | Member | Detail workspace |
| PATCH | /api/v1/workspaces/:workspaceId | Owner/Admin | Ubah metadata workspace |
| GET | /api/v1/workspaces/:workspaceId/members | Member | Daftar anggota |
| POST | /api/v1/workspaces/:workspaceId/members/invitations | Owner/Admin | Undang anggota; bukan prioritas MVP |

Registrasi/login/reset password ditangani Supabase Auth flow. Server-side bootstrap profile/workspace harus idempotent dan tidak bergantung pada callback browser saja.

Daftar anggota workspace tidak dibaca langsung dari tabel membership pada migration awal. Endpoint member directory wajib melakukan pemeriksaan session dan authorization di server; jalur pembacaan anggota untuk owner/admin akan ditambahkan melalui RPC/server query yang ditinjau terpisah.

### Katalog

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| GET | /api/v1/event-types | Public/User | Daftar kategori aktif |
| GET | /api/v1/templates | Public/User | Template aktif dengan filter eventType |
| GET | /api/v1/templates/:templateId | Public/User | Detail dan versi aktif yang dapat dipilih |

Endpoint admin untuk membuat/menerbitkan template tidak termasuk API publik MVP.

### Undangan dan editor

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| GET | /api/v1/workspaces/:workspaceId/invitations | Member | Daftar undangan |
| POST | /api/v1/workspaces/:workspaceId/invitations | Editor+ | Buat draft dari template version |
| GET | /api/v1/invitations/:invitationId | Member | Detail privat undangan |
| PATCH | /api/v1/invitations/:invitationId/content | Editor+ | Validasi dan simpan konten |
| GET | /api/v1/invitations/:invitationId/versions | Member | Riwayat versi |
| POST | /api/v1/invitations/:invitationId/restore-version | Editor+ | Buat versi baru dari versi lama |
| POST | /api/v1/invitations/:invitationId/validate | Editor+ | Validasi kelengkapan |
| GET | /api/v1/invitations/:invitationId/preview | Member | Preview non-publik |

Contoh create:
```json
{
  "eventTypeId": "uuid",
  "templateVersionId": "uuid",
  "title": "Undangan Andi & Siti",
  "eventStartsAt": "2027-06-12T09:00:00+07:00",
  "timezone": "Asia/Jakarta"
}
```

Contoh content update:
```json
{
  "expectedVersion": 3,
  "content": {
    "cover": { "title": "Andi & Siti" },
    "schedule": []
  },
  "changeSummary": "Memperbarui nama dan jadwal"
}
```

expectedVersion digunakan untuk optimistic concurrency. Jika versi telah berubah, API mengembalikan 409 CONFLICT; jangan menimpa perubahan terbaru secara diam-diam.

### Publishing

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| POST | /api/v1/invitations/:invitationId/publish | Owner/Editor sesuai policy | Validasi dan terbitkan versi tertentu |
| POST | /api/v1/invitations/:invitationId/unpublish | Owner/Admin | Tarik dari publik |
| POST | /api/v1/invitations/:invitationId/slug | Owner | Ganti slug secara eksplisit dan buat alias slug lama |
| GET | /api/v1/public/invitations/:slug | Public | Baca proyeksi data publik |
| GET | /api/v1/invitations/:invitationId/publication | Member | Status dan versi publikasi |

Contoh publish:
```json
{
  "expectedVersion": 4,
  "confirm": true
}
```

Server memeriksa membership, permission, status, hasil validasi, slug, dan versi. Client tidak boleh mengatur publication_status melalui PATCH umum.

### Guests dan RSVP

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| GET | /api/v1/invitations/:invitationId/guests | Member | Daftar tamu privat |
| POST | /api/v1/invitations/:invitationId/guests | Editor+ | Tambah tamu |
| PATCH | /api/v1/guests/:guestId | Editor+ | Ubah tamu |
| DELETE | /api/v1/guests/:guestId | Editor+ | Hapus/tandai nonaktif |
| DELETE | /api/v1/invitations/:invitationId | Owner | Mulai soft-delete undangan dan jadwalkan purge |
| DELETE | /api/v1/workspaces/:workspaceId | Owner | Mulai soft-delete workspace dan seluruh resource turunannya |
| POST | /api/v1/public/invitations/:slug/rsvps | Public, rate-limited | Submit RSVP |
| GET | /api/v1/invitations/:invitationId/rsvps | Member | Rekap RSVP privat |
| PATCH | /api/v1/invitations/:invitationId/rsvps/:rsvpId | Member | Koreksi RSVP sesuai policy |

Contoh RSVP untuk mode public:
```json
{
  "guestName": "Nama Tamu",
  "attendanceStatus": "attending",
  "guestCount": 2,
  "message": "Insyaallah hadir"
}
```

Endpoint publik harus memeriksa undangan published, RSVP enabled, mode RSVP, batas guest_count, rate limit, dan idempotency/duplikasi. Mode public menerima submission tanpa guest identity; guest_list wajib memverifikasi guest/token; access_code wajib memverifikasi kode. Jangan mengembalikan daftar RSVP melalui endpoint publik.

### Media

| Method | Path | Auth | Tujuan |
|---|---|---|---|
| POST | /api/v1/workspaces/:workspaceId/media/upload-intent | Member | Minta izin upload terbatas |
| POST | /api/v1/media/complete | Member | Catat metadata setelah upload |
| DELETE | /api/v1/media/:assetId | Member dengan permission | Hapus asset jika tidak direferensikan |

Strategi upload dapat memakai signed URL. Server memverifikasi path, ukuran, MIME type, dan ownership sebelum metadata disahkan.

### Sesi/jadwal acara

Satu invitation memiliki satu acara utama. Daftar sesi/jadwal disimpan sebagai array terstruktur pada content.schedule di invitation_versions.content_json dan diperbarui melalui PATCH /api/v1/invitations/:invitationId/content. Setiap sesi memiliki id stabil, title, startsAt, endsAt opsional, timezone, location, dan sortOrder. Jadwal ikut tersimpan atomik bersama snapshot versi; tidak ada tabel jadwal kedua sebagai sumber kebenaran. Ini bukan model multi-event independen.

## 4. Kontrak event internal

Gunakan nama event stabil dan payload berversi:
- user.bootstrap_requested.v1
- invitation.created.v1
- invitation.content_updated.v1
- invitation.publish_requested.v1
- invitation.published.v1
- invitation.unpublished.v1
- rsvp.submitted.v1
- event.completed.v1
- notification.requested.v1

Setiap event/job memiliki event_id, occurred_at, schema_version, correlation_id, dan payload minimal. Subscriber harus idempotent.

## 5. Kontrak automation job

Field minimum: job_type, payload_json, status, run_at, attempts, max_attempts, idempotency_key, locked_at, last_error, completed_at.

Status: queued, running, succeeded, failed, cancelled. Gunakan lock/claim atomik agar dua worker tidak mengambil job yang sama. Retry memakai exponential backoff dengan batas percobaan. Job permanen gagal masuk failed dan dapat diinspeksi.

MVP boleh menggunakan tabel PostgreSQL sebagai antrean sederhana dengan worker terjadwal. Jangan menganggap Vercel Function dapat berjalan tanpa batas waktu; proses harus sesuai batas runtime platform.

## 6. Kontrak billing (fase kemudian)

| Method | Path | Tujuan |
|---|---|---|
| GET | /api/v1/billing/products | Paket aktif |
| POST | /api/v1/billing/orders | Buat order |
| GET | /api/v1/billing/orders/:orderId | Status order milik workspace |
| POST | /api/v1/webhooks/payments/:provider | Terima webhook provider |

Webhook harus memverifikasi signature/status ke provider sesuai dokumentasi resmi, mencatat event ID unik, memproses idempotent, dan memperbarui order serta entitlement dalam transaksi yang aman. Jangan pernah mengaktifkan entitlement dari query string redirect.

## 7. Retensi dan penghapusan

Penghapusan undangan/workspace oleh owner memulai soft-delete dengan deleted_at dan purge_after. Data tamu dan RSVP tidak dapat diakses publik maupun owner setelah masuk status penghapusan; job terjadwal menghapus data operasional maksimal 30 hari sejak permintaan. Penghapusan tidak dipicu otomatis oleh tanggal acara. Backup mengikuti siklus retensi platform dan tidak dijanjikan terhapus seketika.

## 8. Keamanan API

- Auth dan authorization diperiksa di server pada setiap request.
- RLS menjadi lapisan pertahanan database, bukan pengganti authorization use case.
- Rate limit endpoint publik, khususnya RSVP dan upload intent.
- CORS/CSRF disesuaikan dengan pola autentikasi dan origin.
- Batasi ukuran body dan tipe konten.
- Jangan log Authorization header, cookie, token, password, atau payment secret.
- Gunakan request ID dan correlation ID.
- Error response tidak menampilkan stack trace atau SQL.
- Operasi state transition dilakukan melalui service khusus.
- Semua endpoint memiliki unit/integration test untuk unauthorized, forbidden, invalid input, dan konflik versi.

## 9. Struktur kode yang disarankan

```text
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
    supabase/
    auth/
    validation/
    http/
  shared/
    types/
    errors/
    policies/
    utils/
```

Route Handler hanya menangani HTTP parsing/response. Aturan bisnis berada pada use case/service modul, akses database melalui repository/data access yang tervalidasi. Hindari circular dependency antar modul.
