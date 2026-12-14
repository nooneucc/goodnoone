# GOODNOONE — Spesifikasi Database

- Status: Draft baseline; wajib ditinjau sebelum migration SQL dibuat
- Database: Supabase PostgreSQL
- Schema aplikasi: public (dengan RLS)
- Prinsip: workspace ownership, versioned templates, publication snapshot, provider-agnostic billing

## 1. Konvensi

- Primary key: UUID, default gen_random_uuid().
- Waktu: timestamptz, disimpan UTC.
- Nama tabel/kolom: snake_case.
- Semua tabel bisnis memiliki created_at; tabel mutable juga updated_at.
- Foreign key diberi ON DELETE yang eksplisit. Hindari cascade pada data transaksi/audit.
- Gunakan CHECK/enum untuk status terbatas; keputusan final tipe enum vs CHECK dibuat saat migration.
- JSONB hanya untuk konfigurasi yang memang fleksibel dan divalidasi dengan schema aplikasi.
- Jangan menyimpan data sensitif yang tidak dibutuhkan.
- RLS wajib untuk seluruh tabel di schema yang dapat diakses client.

## 2. Entitas dan kolom inti

### identity dan workspace

| Tabel | Kolom penting | Aturan |
|---|---|---|
| profiles | id PK/FK auth.users, display_name, avatar_path, created_at, updated_at | Satu profile per auth user |
| workspaces | id, name, slug, created_by, deleted_at, purge_after, created_at, updated_at | slug unik; created_by FK profiles; soft-delete fields untuk penghapusan terjadwal |
| workspace_members | id, workspace_id, user_id, role, created_at | UNIQUE(workspace_id,user_id); role owner/admin/editor/viewer; partial UNIQUE(workspace_id) untuk role owner agar satu owner aktif |
| workspace_invitations | id, workspace_id, email, role, token_hash, expires_at, accepted_at, created_by | Token hanya hash; email/role tervalidasi |

Aturan owner: satu workspace harus memiliki setidaknya satu owner. Perubahan owner harus dilakukan melalui use case khusus agar workspace tidak kehilangan owner.

### kategori dan template

| Tabel | Kolom penting | Aturan |
|---|---|---|
| event_types | id, code, name, description, is_active, sort_order | code unik; contoh wedding, birthday, graduation, corporate, other |
| templates | id, event_type_id, code, name, description, status, thumbnail_asset_id, created_by | code unik; status draft/active/archived |
| template_versions | id, template_id, version, schema_json, default_data_json, theme_json, validation_json, created_at, created_by | UNIQUE(template_id,version); immutable setelah publish |

Schema JSON harus mendefinisikan section, field key, tipe data, batas panjang, required, opsi, dan aturan upload. Template version aktif tidak diedit in-place; perubahan membuat versi baru.

### undangan dan publikasi

| Tabel | Kolom penting | Aturan |
|---|---|---|
| invitations | id, workspace_id, event_type_id, template_version_id, title, slug, publication_status, event_status, event_starts_at, event_ends_at, timezone, created_by, deleted_at, purge_after, created_at, updated_at, archived_at | slug unique; FK workspace; status domain terpisah; soft-delete fields |
| invitation_versions | id, invitation_id, version, content_json, change_summary, created_by, created_at | UNIQUE(invitation_id,version); snapshot immutable |
| invitation_publications | id, invitation_id, invitation_version_id, slug, published_at, unpublished_at, published_by, is_current | publikasi menunjuk versi spesifik; slug aktif unik |
| invitation_slug_aliases | id, invitation_id, old_slug, new_slug, created_at, created_by | UNIQUE(old_slug); alias mengarah ke slug terbaru dan tidak boleh direbut undangan lain |
| invitation_schedules | id, invitation_id, title, starts_at, ends_at, timezone, location_json, sort_order, created_at, updated_at | beberapa sesi dalam satu acara utama; urutan eksplisit; ends_at > starts_at bila diisi |
| invitation_settings | invitation_id PK, rsvp_enabled, rsvp_mode, rsvp_access_code_hash nullable, public_fields_json, settings_json, updated_at | rsvp_mode: public/guest_list/access_code; access code hanya hash; pengaturan tervalidasi server-side |

Catatan: invitation_versions menyimpan konten undangan yang sudah divalidasi. invitation_publications adalah jejak versi yang pernah dipublikasikan. Data publik harus dibentuk melalui query/view/function server yang hanya mengeluarkan field publik. Jangan membuka tabel privat langsung ke anon role.

### tamu dan RSVP

| Tabel | Kolom penting | Aturan |
|---|---|---|
| guests | id, invitation_id, display_name, email, phone, group_label, invitation_code_hash, created_at, updated_at | data privat; kode undangan disimpan hash bila digunakan |
| rsvps | id, invitation_id, guest_id nullable, guest_name, attendance_status, guest_count, message, submitted_at, updated_at, request_fingerprint | validasi status; batas guest_count; indeks invitation_id |
| rsvp_events | id, rsvp_id, event_type, payload_json, created_at | audit perubahan RSVP; minimalkan data pribadi |

attendance_status MVP: attending, not_attending, maybe. guest_id boleh null untuk mode public; mode guest_list wajib memverifikasi guest/token dan mode access_code wajib memverifikasi kode. Kode akses disimpan sebagai hash, tidak dalam teks biasa.

### media, jobs, audit

| Tabel | Kolom penting | Aturan |
|---|---|---|
| media_assets | id, workspace_id, invitation_id nullable, storage_bucket, storage_path, mime_type, size_bytes, checksum, uploaded_by, created_at | UNIQUE(bucket,path); validasi mime/size; ownership |
| automation_jobs | id, workspace_id nullable, job_type, payload_json, status, run_at, attempts, max_attempts, idempotency_key, locked_at, last_error, completed_at, created_at | UNIQUE(idempotency_key); status queued/running/succeeded/failed/cancelled |
| notification_logs | id, workspace_id, invitation_id, channel, recipient_ref, template_key, status, provider_ref, sent_at, error_code, created_at | jangan simpan secret; minimalkan alamat penerima |
| audit_logs | id, workspace_id nullable, actor_user_id nullable, action, resource_type, resource_id, metadata_json, created_at | append-only; jangan simpan token/secret |
| idempotency_keys | id, scope, key, request_hash, response_json, expires_at, created_at | UNIQUE(scope,key); retensi terbatas |

### billing (disiapkan, belum diaktifkan)

| Tabel | Kolom penting | Aturan |
|---|---|---|
| products | id, code, name, is_active, metadata_json | code unik |
| product_prices | id, product_id, currency, amount_minor, billing_interval, is_active | nominal integer satuan terkecil; versi harga tidak ditimpa |
| orders | id, workspace_id, user_id, order_number, status, currency, total_minor, created_at | order_number unik; status pending/paid/failed/expired/refunded |
| payment_attempts | id, order_id, provider, provider_reference, status, amount_minor, expires_at, created_at | provider-agnostic; jangan simpan data kartu |
| payment_webhook_events | id, provider, provider_event_id, payload_hash, received_at, processed_at, processing_status | UNIQUE(provider,provider_event_id); simpan payload minimum yang diperlukan |
| entitlements | id, workspace_id, feature_code, limit_value, valid_from, valid_until, source_type, source_id | hak akses tidak diturunkan langsung dari client atau status redirect |
| subscriptions | id, workspace_id, product_id, status, current_period_start, current_period_end, cancel_at_period_end | hanya jika model langganan benar-benar digunakan |

Semua nilai uang menggunakan integer minor units dan currency ISO 4217. Midtrans menjadi adapter provider, bukan sumber kebenaran entitlement.

## 3. Relasi utama

- auth.users 1—1 profiles.
- profiles M—N workspaces melalui workspace_members.
- event_types 1—N templates.
- templates 1—N template_versions.
- workspaces 1—N invitations.
- template_versions 1—N invitations.
- invitations 1—N invitation_versions.
- invitations 1—N invitation_publications.
- invitations 1—N invitation_schedules dan invitation_slug_aliases.
- invitations 1—N guests dan rsvps.
- workspaces 1—N media_assets.
- invitations 1—N media_assets.
- workspaces 1—N automation_jobs, audit_logs, orders, dan entitlements.

## 4. Indeks dan constraint minimum

- UNIQUE(workspaces.slug).
- UNIQUE(workspace_members.workspace_id, workspace_members.user_id).
- Partial UNIQUE(workspace_members.workspace_id) WHERE role = 'owner'.
- UNIQUE(event_types.code), UNIQUE(templates.code).
- UNIQUE(template_versions.template_id, template_versions.version).
- UNIQUE(invitations.slug).
- UNIQUE(invitation_slug_aliases.old_slug); validasi lintas tabel memastikan slug aktif tidak bertabrakan dengan alias dan sebaliknya.
- UNIQUE(invitation_versions.invitation_id, invitation_versions.version).
- Index pada seluruh FK yang sering dipakai.
- Index invitations(workspace_id, created_at DESC).
- Index invitations(publication_status, slug).
- Index guests(invitation_id), rsvps(invitation_id, submitted_at DESC).
- Index automation_jobs(status, run_at).
- CHECK guest_count >= 1 dan size_bytes >= 0.
- CHECK event_ends_at > event_starts_at jika keduanya diisi.

Slug aktif dan alias lama sama-sama direservasi secara global. Penggantian slug dilakukan dalam transaksi: simpan alias lama, ubah slug aktif, dan perbarui seluruh alias milik undangan agar langsung menunjuk slug terbaru (tanpa rantai redirect). Resolver harus mencegah loop. Unpublish tidak otomatis melepaskan slug. Penghapusan undangan menonaktifkan slug dan alias melalui lifecycle penghapusan.

## 5. RLS dan akses

- profiles: user membaca/mengubah profile sendiri; akses admin terpisah.
- workspaces: anggota dapat membaca; hanya owner/admin dapat mengubah sesuai kebijakan.
- workspace_members: anggota dapat melihat daftar anggota; hanya owner/admin mengelola.
- templates/event_types: read-only untuk user; mutasi hanya jalur admin server.
- invitations, versions, settings, schedules, slug aliases, guests, rsvps, media: akses berdasarkan keanggotaan workspace dan permission.
- automation_jobs, notification_logs, audit_logs: tidak dapat diakses publik; operasi melalui server-side.
- billing tables: akses terbatas pada workspace terkait; perubahan status pembayaran hanya server-side.
- public anonymous: tidak diberi SELECT langsung pada tabel privat. Gunakan endpoint server atau fungsi terkontrol untuk halaman publik dan RSVP.

Untuk UPDATE policies, sertakan USING dan WITH CHECK yang tepat. Pastikan SELECT policy juga ada bila operasi UPDATE memerlukan pembacaan. Jangan mengandalkan user_metadata untuk otorisasi. Jangan mengekspos service_role key.

## 6. Storage

- Bucket privat untuk upload sumber.
- Path mengandung workspace_id dan asset UUID, bukan nama file mentah sebagai identitas.
- Upload, read, update, delete memerlukan policy Storage yang sesuai.
- Asset publik hanya disajikan melalui mekanisme publikasi yang disengaja.
- Batasi MIME type dan ukuran file; verifikasi file di server bila diperlukan.
- Penghapusan file harus mempertimbangkan referensi versi undangan.

## 7. Strategi migration

1. Migration 001: extension/utility yang diperlukan, enums/checks, profiles, workspaces, workspace_members; termasuk soft-delete fields dan constraint satu owner aktif.
2. Migration 002: event_types, templates, template_versions.
3. Migration 003: invitations, invitation_versions, invitation_publications, invitation_slug_aliases, invitation_schedules, invitation_settings.
4. Migration 004: guests, rsvps, rsvp_events, termasuk verifikasi mode guest_list/access_code.
5. Migration 005: media_assets dan Storage policies.
6. Migration 006: automation_jobs, notification_logs, audit_logs, idempotency_keys.
7. Migration 007: billing foundation, hanya setelah domain komersial disetujui.
8. Migration terpisah untuk RLS, indexes, triggers, dan helper functions bila membantu review.

Setiap migration harus dapat diterapkan berurutan pada database kosong dan diuji di lingkungan non-production. Jalankan pemeriksaan RLS/advisors setelah implementasi. Hindari SECURITY DEFINER kecuali ada alasan, search_path tetap, dan review keamanan.

## 8. Keputusan domain yang telah ditetapkan

1. RSVP memiliki tiga mode per undangan: public, guest_list, access_code. Mode public menerima submission tanpa daftar tamu dengan rate limit dan anti-spam; guest_list memerlukan guest/token yang valid; access_code memerlukan kode yang diverifikasi server. Simpan kode undangan dan kode akses dalam bentuk hash.
2. Satu undangan memiliki satu acara utama dan dapat memiliki banyak sesi/jadwal melalui invitation_schedules.
3. Slug boleh diganti setelah publikasi. Slug lama menjadi alias yang diarahkan ke slug terbaru. Slug aktif dan alias harus unik secara global dan tidak dilepas saat unpublish.
4. MVP hanya mengaktifkan satu owner per workspace; UI kolaborasi belum tersedia. Tabel membership/role tetap disiapkan.
5. Data tamu/RSVP dipertahankan selama undangan/workspace aktif. Penghapusan oleh owner menggunakan soft-delete, lalu purge data operasional maksimal 30 hari. Acara yang telah lewat tidak memicu purge otomatis. Backup mengikuti retensi backup tersendiri.

Dokumen ini adalah kontrak desain database, bukan migration SQL siap produksi.
