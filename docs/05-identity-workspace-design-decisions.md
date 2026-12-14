# GOODNOONE — Keputusan Desain Identity dan Workspace

Status: Migration 001 telah diterapkan ke project Supabase GOODNOONE dan diverifikasi.

## Kepemilikan workspace

- `workspaces.owner_user_id` adalah satu-satunya sumber kebenaran owner.
- `workspace_members` hanya menyimpan anggota dengan role `admin`, `editor`, atau `viewer`; role `owner` tidak diduplikasi. Bootstrap memberi owner role `editor`; hak owner berasal dari `workspaces.owner_user_id`, sehingga transfer tidak meninggalkan hak admin pada owner lama.
- Deferred composite foreign key `(workspaces.id, owner_user_id) -> workspace_members(workspace_id, user_id)` memastikan setiap workspace yang commit selalu memiliki tepat satu owner yang juga merupakan anggota.
- Owner tidak dapat dikeluarkan sebelum ownership dipindahkan. Transfer hanya dapat ditujukan ke anggota yang sudah ada dan dilakukan dalam satu transaksi.
- Owner lama tetap menjadi anggota dengan role yang sudah dimilikinya setelah transfer; demosi/penghapusan keanggotaan dilakukan melalui operasi terpisah yang diaudit.
- Bootstrap default workspace bersifat idempotent melalui `bootstrap_default_workspace`; satu default workspace per owner dijamin oleh partial unique index. Saat workspace dipindahkan, flag `is_default` pada workspace tersebut direset agar tidak bertabrakan dengan default workspace milik owner baru. Kepemilikan tidak mensyaratkan setiap user selalu memiliki default workspace.
- Fungsi bootstrap dan transfer menggunakan `SECURITY INVOKER`.
- Dua helper authorization di schema `private` menggunakan `SECURITY DEFINER` secara terbatas untuk mencegah rekursi RLS. Keduanya memakai `search_path=''`, nama tabel fully-qualified, tanpa dynamic SQL, dan EXECUTE hanya diberikan kepada `authenticated`; schema `private` tidak diekspos sebagai API.

## Akses membership pada migration awal

- User hanya dapat membaca baris membership miliknya sendiri melalui RLS dasar.
- Owner/admin dapat menambahkan anggota.
- Perubahan role, penghapusan anggota, dan daftar anggota lengkap belum diekspos langsung; dibutuhkan jalur server/RPC yang memiliki authorization eksplisit dan menghindari policy RLS rekursif.
- Tidak ada `service_role` key di browser.
- Pengujian SQL otomatis dijalankan pada PostgreSQL 17 disposable melalui GitHub Actions, dengan Auth compatibility stub; ini memvalidasi SQL inti dan RLS, tetapi bukan pengganti pengujian penuh pada Supabase Auth/Storage/Realtime.

## Reservasi slug undangan

- Satu tabel `slug_registry` menjadi sumber kebenaran slug aktif dan alias.
- `slug` menjadi primary key global, sehingga slug aktif tidak dapat bentrok dengan alias.
- `route_kind=current` memiliki `redirect_to=NULL`; `route_kind=alias` memiliki target slug current milik invitation yang sama.
- Partial unique index membatasi maksimal satu current slug per invitation. Draft boleh belum memiliki slug; publikasi wajib membuat satu current slug.
- Penggantian slug adalah satu transaksi: insert current baru, ubah current lama menjadi alias, dan arahkan seluruh alias lama langsung ke current terbaru.
- Alias tidak membentuk rantai, tidak boleh self-reference, dan tidak dilepas saat unpublish. Registry dihapus hanya pada purge final sesuai retensi.

## Batas implementasi

Migration `20261214085726_identity_workspace_foundation.sql` menyiapkan profiles, workspaces, workspace_members, RLS, bootstrap default workspace, dan transfer ownership. Migration ini telah dijalankan pada project Supabase GOODNOONE. Tabel dibuat kosong; tidak ada data pengguna yang dimigrasikan. `slug_registry` akan dibuat pada migration publikasi setelah tabel invitations tersedia.


## Katalog event dan template

- `event_types` menjadi katalog kategori acara terpusat. User hanya dapat membaca kategori aktif; pengelolaan katalog hanya melalui jalur server.
- Migration katalog menyediakan kategori umum dan kategori yang lazim dipakai di Indonesia, tanpa mengunci sistem pada satu jenis acara.
- `templates` mengacu ke satu event type. Status `draft`, `active`, atau `archived`; template active wajib menunjuk `current_version_id` yang berasal dari template itu sendiri dan sudah diterbitkan.
- `template_versions` menyimpan schema, default data, theme, dan validation sebagai JSON object. Setelah `published_at` terisi, versi tidak dapat diubah atau dihapus; perubahan harus membuat versi baru.
- User terautentikasi hanya dapat membaca event type aktif, template active, dan versi yang telah diterbitkan. Role client tidak memiliki hak tulis langsung.
- Tidak ada template visual yang di-seed pada migration ini. Template pertama dibuat setelah sistem editor dan kontrak konten disepakati.
- Thumbnail template ditunda sampai media/storage migration agar tidak membuat FK placeholder.


Status migration katalog: `20261214091152_event_catalog_templates.sql` telah diterapkan ke project Supabase GOODNOONE. Kategori awal berjumlah 16; belum ada template visual yang dibuat.


## Invitation, publication, dan slug lifecycle

- Invitation dimiliki workspace dan wajib memakai event type yang sama dengan template aktif serta template version yang sudah diterbitkan.
- Setiap penyimpanan konten membuat row baru di `invitation_versions`; snapshot lama tidak pernah diedit atau dihapus.
- `invitations.current_version_id` menunjuk snapshot draft terkini dengan composite FK agar tidak dapat menunjuk versi milik invitation lain.
- Publication menunjuk satu versi spesifik. Hanya ada satu publication current; unpublish menutup record tersebut sekali dan mengubah status invitation melalui trigger. Riwayat publication tidak dihapus.
- Slug disimpan di registry global. Slug current dan alias sama-sama unik global. Alias wajib langsung mengarah ke current slug milik invitation yang sama; alias chain dilarang.
- Perubahan slug dijalankan dalam satu transaksi melalui `change_invitation_slug`; seluruh alias diarahkan langsung ke slug current baru. Unpublish tidak melepas slug.
- RSVP settings dibuat otomatis saat invitation dibuat. Access code hanya disimpan sebagai hash.
- Tabel invitation tidak diberi akses anon langsung. Halaman publik dan RSVP akan menggunakan server-side safe projection/endpoint pada tahap berikutnya.
- Anggota workspace dapat membaca invitation; role viewer read-only; admin/editor dapat mengelola draft dan publikasi melalui kebijakan RLS yang dibatasi kolom.
