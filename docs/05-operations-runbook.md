# Operations Runbook

Dokumen ini untuk operasi harian, troubleshooting, dan verifikasi stabilitas CKP.

## 1. Health Check Harian

## 1.1 App Level
- Login berhasil.
- Buka dashboard tanpa crash.
- Tambah 1 transaksi dari chat/manual berhasil.
- Riwayat transaksi menampilkan data baru.

## 1.2 Sync Level
- Manual sync dari `Sync Settings` sukses.
- `Pending Changes` tidak terus bertambah tanpa alasan.

## 1.3 Realtime Level
- Pada skenario dua user satu grup: perubahan message/transaksi diterima user lain.
- Jika tidak, cek fallback outbox worker.

## 2. Runbook Sync Issue

Gejala umum:
- Data local sudah berubah, cloud tidak ikut.
- Setelah login data cloud lama tidak muncul.

Langkah diagnosis:
1. Verifikasi user login aktif.
2. Jalankan manual sync (`SyncService.syncAll`).
3. Cek `sync_last_at` (jika perlu reset full sync).
4. Pastikan tabel dan RLS policy cloud benar.
5. Lihat log error FK atau RLS denied.

Aksi cepat:
- Force full sync (reset last sync) dari menu sinkronisasi.
- Untuk user switch issue: logout/login ulang (app memang clear local saat switch user).

Tambahan untuk kasus reset dompet grup:
1. Deploy Edge Function `group_reset`:
   - `supabase functions deploy group_reset`
2. Pastikan env function tersedia:
   - `SUPABASE_URL`
   - `SUPABASE_SERVICE_ROLE_KEY`
3. Validasi log app:
   - sukses: `function group_reset status=2xx`
   - gagal: `function group_reset failed ...`

## 3. Runbook Realtime Issue

Gejala:
- User B tidak menerima perubahan dari user A.

Langkah diagnosis:
1. Cek tabel target sudah enabled di Supabase Realtime.
2. Cek subscription channel status/log di app.
3. Cek RLS policy untuk `messages`/`group_members` dan tabel terkait.
4. Cek worker outbox berjalan (Edge Function atau Node fallback).
5. Verifikasi `realtime_outbox` terisi dan row diproses (`sent=true`).

Referensi:
- `docs/realtime_setup.md`
- `docs/realtime_outbox_README.md`
- `docs/REALTIME_WORKER_SETUP.md`

## 4. Runbook Auth Issue

Gejala:
- Login gagal padahal kredensial benar.
- Register sukses tapi tidak bisa akses data.

Langkah:
1. Cek status provider auth di Supabase.
2. Cek apakah row `public.users` terbentuk.
3. Cek config Google Sign-In (jika provider Google dipakai).
4. Cek deep link/reset password config.

Referensi:
- `docs/supabase_setup.md`
- `docs/google_signin_setup.md`
- `docs/SUPABASE_RESET_PASSWORD_CONFIG.md`

## 5. Runbook Push Notification

Gejala:
- Push tidak masuk ke device.

Langkah:
1. Cek token device tersimpan di `device_tokens`.
2. Cek Firebase config app (Android/iOS).
3. Cek env Edge Function `send_push`:
   - `SUPABASE_URL`
   - `SUPABASE_SERVICE_ROLE_KEY`
   - `FIREBASE_SERVICE_ACCOUNT_JSON`
   - `FIREBASE_PROJECT_ID` (opsional).
4. Cek log app untuk invoke push:
   - sukses: `send_push ok`
   - gagal: `send_push FunctionException` / `send_push unexpected`.
5. Trigger test push manual.

Catatan:
- Arsitektur push saat ini memakai FCM HTTP v1 (bukan legacy key).
- Untuk iOS, validasi APNs key di Firebase dan capability Xcode (`Push Notifications` + `Background Modes > Remote notifications`).

## 6. Data Safety & Recovery

Prinsip:
- Local DB adalah operational source saat user bekerja.
- Cloud adalah sinkronisasi lintas device/anggota grup.

Tindakan aman sebelum operasi berisiko:
- Lakukan sync manual.
- Snapshot tabel cloud penting (export SQL/CSV jika perlu).

## 7. Release Verification Checklist

Sebelum release:
1. Smoke test auth (register/login/logout/reset password).
2. Smoke test transaksi (chat/manual/OCR/voice minimal basic path).
3. Smoke test dashboard/goals/accounts/categories.
4. Smoke test grup (invite/accept/view member).
5. Verifikasi sync + realtime dua akun.
6. Verifikasi notifikasi lokal dan push (jika aktif).
7. Jalankan `flutter test`.

## 8. Known Risks

- FastText native inference belum fully production.
- Beberapa fitur bergantung pada konfigurasi RLS yang tepat; salah policy bisa tampak seperti bug app.
- Dokumen SQL fix historis banyak; perlu disiplin memilih migration canonical.

## 9. Logging yang Perlu Dipantau

- Startup init logs (`main.dart`).
- Sync logs (`sync_service.dart`).
- Realtime logs (`realtime_sync_service.dart`).
- Auth transition logs (`auth_service.dart`).

## 10. Escalation Path (Tim)

Jika insiden tidak selesai dalam 30-60 menit:
1. Capture log app + query error Supabase.
2. Simpan langkah reproduksi ringkas.
3. Escalate ke owner backend/sync untuk verifikasi RLS/realtime infra.
