# System Architecture

## 1. Gambaran Umum

CKP menggunakan arsitektur hybrid:
- Client: Flutter app (single codebase multi-platform).
- Local DB: SQLite (`sqflite`) sebagai source of truth saat runtime user.
- Cloud backend: Supabase (PostgreSQL, Auth, Realtime, Functions).

Arsitektur ini memungkinkan aplikasi tetap usable offline sekaligus mendukung kolaborasi cloud.

## 2. High-Level Diagram

```text
UI Screens -> Services Layer -> SQLite Local DB
                      |
                      | sync/reconcile
                      v
                 Supabase Postgres
                 + RLS + Auth
                      |
                      v
              Supabase Realtime
          (postgres changes / broadcast)
                      |
                      v
      Edge Function realtime-outbox-worker
      (fallback event relay from outbox table)
```

## 3. Layer Aplikasi Flutter

### 3.1 Presentation Layer
- Folder: `lib/screens/`, `lib/widgets/`.
- Tanggung jawab:
  - menangkap aksi user,
  - menampilkan data,
  - mengatur navigasi.

### 3.2 Service Layer
- Folder: `lib/services/`.
- Tanggung jawab:
  - business logic,
  - koordinasi data lokal + cloud,
  - integrasi platform/API eksternal.

Service inti:
- `DBService`: CRUD SQLite + models + migrations.
- `AuthService`: Supabase auth lifecycle.
- `SyncService`: sync full-cycle upload/download dan conflict handling.
- `RealtimeSyncService`: apply perubahan realtime ke local DB.
- `AutoSyncService`: pending queue + trigger saat online.
- `ParserService`: NLP parsing intent/transaksi.

### 3.3 Data Layer
- Local: SQLite table dengan kolom sync metadata (`updatedAt`, `version`, `deletedAt`).
- Remote: Supabase tables snake_case dengan foreign key + RLS.

## 4. App Bootstrap Sequence

`lib/main.dart` menjalankan urutan init berikut:
1. `dotenv.load()`.
2. locale & date formatting init.
3. `initSupabase()`.
4. enable `GroupService` remote mode (`supabase`).
5. `Firebase.initializeApp()`.
6. inisialisasi `PushService`, `SmartNotificationService`, `AutoSyncService`, `RealtimeSyncService`.
7. deep link listener (`ckp://reset-password?...`).
8. periodic invoke Edge Function `realtime-outbox-worker`.

## 5. Data Consistency Strategy

## 5.1 Local-first writes
Semua transaksi operasi user ditulis lokal terlebih dahulu agar UX cepat dan tahan offline.

## 5.2 Sync policy
- Sync timestamp disimpan di shared preferences.
- Ada buffer 2 jam saat query incremental untuk mencegah missed data karena clock skew.
- Sync order mengikuti dependency FK antar tabel.

## 5.3 Conflict strategy
Dukungan strategi di `SyncService`:
- `last_write_wins` (default),
- `local_wins`,
- `remote_wins`.

## 6. Realtime Strategy

Dua jalur event:
1. Postgres changes subscription untuk tabel tertentu (`group_id`/`user_id` filtered).
2. Broadcast channel outbox (`outbox:messages`) sebagai fallback saat replicator tidak ideal.

`RealtimeSyncService` mengubah payload remote ke format local, lalu upsert ke SQLite.

## 7. Security Architecture

- Auth: Supabase Auth session/JWT.
- Data access: RLS di setiap tabel cloud yang sensitif.
- Service role key:
  - hanya untuk Edge Function/worker/server scripts,
  - tidak boleh ada di Flutter client.

## 8. Integrasi Eksternal

1. Firebase Cloud Messaging
- menerima push,
- token disimpan ke table `device_tokens`.

2. ML Kit OCR
- ekstraksi data dari gambar struk.

3. Speech-to-Text
- transkrip input suara transaksi.

4. FastText
- tersedia jalur service + model loading,
- native bridge saat ini masih stub di Android/iOS.

## 9. Struktur Data Inti

Entitas inti lokal/cloud:
- users
- groups, group_members, group_invites
- accounts, categories, goals
- messages, transactions
- gold_types, gold_holdings, gold_transactions
- notifications, device_tokens

Referensi schema cloud: `supabase/db_schema.txt`.

## 10. Failure Modes yang Sudah Diantisipasi

- Offline mode: pending queue + retry.
- User switch: local reset untuk cegah data cross-account.
- FK missing saat sync: beberapa flow sanitize data sebelum upsert.
- Realtime unavailable: fallback periodic sync + outbox worker.

## 11. Catatan Evolusi Arsitektur

Repo memiliki banyak dokumen fix/migration historis di `docs/`. Dokumen ini menangkap state arsitektur saat ini, bukan seluruh sejarah perubahan.
