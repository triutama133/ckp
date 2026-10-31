# Feature Guide

Dokumen ini menjelaskan setiap fitur utama: tujuan, user flow, komponen kode, data yang terlibat, dan catatan teknis.

## 1. Authentication

### Tujuan
Mengelola login/register user dan lifecycle session cloud.

### User Flow
1. User register (email/password) atau login Google.
2. Session aktif tersimpan di Supabase Auth.
3. Setelah login, app langsung sync data user.
4. Saat logout, app melakukan best-effort final sync lalu clear data lokal.

### Kode Terkait
- `lib/services/auth_service.dart`
- `lib/screens/login_screen.dart`
- `lib/screens/register_screen.dart`
- `lib/screens/forgot_password_screen.dart`
- `lib/screens/reset_password_screen.dart`
- `lib/screens/splash_screen.dart`

### Data
- Supabase `auth.users` (managed by Supabase)
- Supabase `public.users` (profile app-level)
- Shared preferences: cache `user_id`, sync timestamp

### Catatan
- User switch memicu wipe data lokal untuk mencegah data user lama terbawa.

## 2. Dashboard

### Tujuan
Memberikan ringkasan performa keuangan per periode.

### User Flow
1. User pilih periode (harian, mingguan, bulanan, custom).
2. App hitung income/expense/saving dan metrik turunan.
3. Insight card ditampilkan berdasarkan pola transaksi.

### Kode Terkait
- `lib/screens/dashboard_screen.dart`
- `lib/services/db_service.dart` (`getDashboardStats`, `getTotalsBetween`)
- `lib/services/notification_service.dart`

### Data
- `transactions`, `goals`, `accounts`, `gold_*`

### Catatan
- Dashboard tetap bisa menampilkan data lokal walau offline.

## 3. Chat Transaction (NLP)

### Tujuan
Memungkinkan pencatatan transaksi cepat melalui bahasa natural.

### User Flow
1. User mengetik pesan transaksi di `ChatScreen`.
2. `ParserService` mendeteksi intent:
   - add transaction,
   - list,
   - summary,
   - delete,
   - reset.
3. Jika transaksi valid, app membuat entry lokal.
4. Sistem menampilkan konfirmasi/respon sistem.

### Kode Terkait
- `lib/screens/chat_screen.dart`
- `lib/services/parser_service.dart`
- `lib/services/db_service.dart`

### Kemampuan Parser
- Parsing nominal (format Indonesia: ribu/juta/miliar).
- Parsing tanggal relatif (`hari ini`, `kemarin`, `besok`).
- Klasifikasi kategori berbasis keyword/merchant/fuzzy.
- Deteksi account source dan goal terkait.
- Split bill heuristik.
- Delete intent parsing.

### Catatan
- Parser rule-based agar mudah di-debug; FastText dipakai sebagai fallback, bukan satu-satunya logika.

## 4. Manual Transaction

### Tujuan
Memberi jalur input deterministic saat user butuh kontrol field penuh.

### User Flow
1. User isi form nominal, kategori, akun, deskripsi, tanggal, tipe.
2. Data disimpan ke SQLite.
3. Auto-sync kirim ke cloud jika online.

### Kode Terkait
- `lib/screens/manual_transaction_screen.dart`
- `lib/services/db_service.dart`
- `lib/services/auto_sync_service.dart`

## 5. OCR Receipt

### Tujuan
Ekstraksi data struk menjadi nominal transaksi.

### User Flow
1. User scan via kamera atau gallery.
2. ML Kit baca teks pada gambar.
3. Service mencoba menemukan merchant, tanggal, total, dan item.
4. Nilai total bisa dipakai untuk draft transaksi.

### Kode Terkait
- `lib/services/ocr_service.dart`
- Integrasi di `lib/screens/chat_screen.dart`

### Catatan
- OCR parsing tetap heuristik, user tetap bisa edit sebelum simpan final.

## 6. Voice Input

### Tujuan
Input hands-free untuk transaksi cepat.

### User Flow
1. User menekan mic.
2. App request microphone permission.
3. Speech ditranskrip (`id_ID`).
4. Hasil teks diproses parser seperti input chat biasa.

### Kode Terkait
- `lib/services/voice_service.dart`
- Integrasi di `lib/screens/chat_screen.dart`

## 7. Transaction History

### Tujuan
Audit trail transaksi dan operasi edit/hapus.

### User Flow
1. User buka riwayat.
2. Filter berdasarkan periode/kategori/grup.
3. User edit atau soft-delete transaksi.

### Kode Terkait
- `lib/screens/transaction_history_screen.dart`
- `lib/services/db_service.dart`

## 8. Accounts (Sumber Dana)

### Tujuan
Memisahkan saldo per akun agar tracking arus kas lebih akurat.

### User Flow
1. User tambah/edit akun (cash/bank/ewallet/cc).
2. User bisa adjust balance.
3. Transaksi dapat terkait ke account tertentu.

### Kode Terkait
- `lib/screens/accounts_screen.dart`
- `lib/services/db_service.dart`

### Data
- `accounts`
- relasi `transactions.accountId`

## 9. Categories

### Tujuan
Kustomisasi kategori agar cocok dengan pola transaksi user.

### User Flow
1. User tambah/edit/hapus kategori.
2. Dapat generate kategori default/group.
3. Parser memanfaatkan kategori custom + keyword.

### Kode Terkait
- `lib/screens/categories_screen.dart`
- `lib/services/db_service.dart`
- `lib/services/parser_service.dart`

### Data
- `categories`

## 10. Goals (Target Tabungan)

### Tujuan
Membantu user memantau progress terhadap target finansial.

### User Flow
1. User buat goal (target amount, due date opsional, akun terkait).
2. User kontribusi dana ke goal.
3. Progress dan status selesai diperbarui otomatis.

### Kode Terkait
- `lib/screens/goals_screen.dart`
- `lib/services/db_service.dart`

### Data
- `goals`
- relasi opsional ke `accounts` dan `transactions`

## 11. Gold Savings

### Tujuan
Mencatat investasi/tabungan emas per jenis, holding, dan histori transaksi.

### User Flow
1. User buat jenis emas (`gold_types`).
2. Catat holdings (`gold_holdings`).
3. Catat transaksi beli/jual/cicil (`gold_transactions`).
4. Lihat ringkasan valuation.

### Kode Terkait
- `lib/screens/gold_savings_screen.dart`
- `lib/services/db_service.dart`

## 12. Group Collaboration

### Tujuan
Mendukung skenario shared finance.

### User Flow
1. User membuat grup.
2. Owner/admin mengundang member (token/email).
3. Member accept invite.
4. Data scope group disinkronkan dan dapat dilihat bersama.

### Kode Terkait
- `lib/services/group_service.dart`
- `lib/screens/group_settings.dart`
- `lib/screens/accept_invite.dart`
- `lib/services/invitation_handler.dart`

### Data
- `groups`, `group_members`, `group_invites`
- `transactions/messages/...` dengan `groupId` + `scope`

## 13. Sync Management

### Tujuan
Menjaga konsistensi data local/cloud dengan toleransi offline.

### User Flow
1. User melakukan operasi data di app.
2. Data masuk local DB.
3. Sync service push ke cloud saat memungkinkan.
4. Perubahan cloud ditarik balik ke local.

### Kode Terkait
- `lib/services/sync_service.dart`
- `lib/services/auto_sync_service.dart`
- `lib/screens/sync_settings_screen.dart`
- `lib/screens/pending_changes_screen.dart`

## 14. Realtime Updates

### Tujuan
Membuat perubahan group data cepat terlihat di perangkat anggota lain.

### Mekanisme
- Subscription Postgres changes berdasarkan `group_id`/`user_id`.
- Broadcast fallback channel `outbox:messages`.

### Kode Terkait
- `lib/services/realtime_sync_service.dart`
- `supabase/functions/realtime-outbox-worker/index.ts`
- `scripts/outbox_and_trigger.sql`

## 15. Notifications

### 15.1 Push Notifications
- Registrasi FCM token per device ke Supabase.
- Edge function `send_push` dapat mengirim push ke token user.

Kode:
- `lib/services/push_service.dart`
- `supabase/functions/send_push/index.ts`

### 15.2 Smart Local Insights
- Aplikasi menganalisis data lokal untuk warning/insight.
- Notifikasi lokal dapat dijadwalkan.

Kode:
- `lib/services/notification_service.dart`
- `lib/screens/notifications_screen.dart`

## 16. Onboarding dan Tutorial

### Tujuan
Memastikan first-time user memahami flow inti app.

### Kode
- `lib/services/onboarding_service.dart`
- `lib/services/tutorial_service.dart`
- `lib/widgets/feature_hint.dart`

## 17. FastText Support

### Status
- `FastTextService` tersedia.
- Native bridge Android/iOS masih stub (belum inferensi production-grade).
- Model rules kecil disediakan di `assets/fasttext/rules.model` sebagai fallback awal.

### Kode
- `lib/services/fasttext_service.dart`
- `android/app/src/main/kotlin/.../FastTextStub.kt`
- `ios/Runner/FastTextStub.swift`
- `tools/fasttext/*`
