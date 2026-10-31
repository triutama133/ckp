# Setup FCM (Firebase Cloud Messaging)

Dokumen ini untuk mengaktifkan push notifikasi saat app background/terminated.

## 1. Status Implementasi di App

Sudah diimplementasikan:
- Firebase init + background handler: `lib/main.dart`
- Register token ke Supabase `device_tokens`: `lib/services/push_service.dart`
- Refresh token otomatis + auth-state sync token
- Local notification saat push diterima foreground
- Trigger push saat row `notifications` dibuat dari:
  - `lib/services/db_service.dart`
  - `lib/screens/chat_screen.dart`
  - `lib/services/group_service.dart`

## 2. Firebase Console

1. Buka Firebase Project yang sama dengan file:
- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`

2. Cloud Messaging:
- Pastikan Cloud Messaging aktif.
- Tidak perlu Legacy Server Key.
- Gunakan Service Account JSON untuk FCM HTTP v1.

3. iOS APNs:
- Upload APNs Auth Key (`.p8`) di Firebase > Project Settings > Cloud Messaging.
- Gunakan Team ID, Key ID, dan bundle id iOS yang sesuai.

## 3. Supabase Edge Function

Function yang dipakai: `supabase/functions/send_push/index.ts`

Set env di Supabase:
- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON` (isi full JSON 1 baris/string)
- `FIREBASE_PROJECT_ID` (opsional jika JSON sudah punya `project_id`)

Deploy function:
```bash
supabase functions deploy send_push
```

## 3.1 Server-side Chat Notification Trigger (Recommended)

Supaya notifikasi chat tetap tercatat walau client gagal memanggil logic notif,
aktifkan trigger SQL:

- File migration: `supabase/migrations/20260215_chat_notifications_trigger.sql`
- Jalankan di Supabase SQL Editor (copy-paste isi file), atau lewat migration workflow.

## 4. iOS Xcode (Wajib Manual)

Di `ios/Runner.xcworkspace`:
1. Target `Runner` > Signing & Capabilities:
- Add `Push Notifications`
- Add `Background Modes` lalu centang `Remote notifications`

2. Jalankan di device fisik (simulator iOS tidak menerima push remote FCM).

## 5. Android

Sudah ditambahkan permission:
- `android.permission.POST_NOTIFICATIONS`

Jika Android 13+, user harus grant izin notifikasi.

## 6. Verifikasi Cepat

1. Login di 2 device (akun berbeda, satu grup).
2. Pastikan tabel `device_tokens` berisi token masing-masing device.
3. Kirim chat/transaksi grup dari device A.
4. Cek device B menerima push saat app background.
5. Cek tabel `notifications` juga terisi.

## 7. Troubleshooting

- Tidak ada token di `device_tokens`:
  - cek user sudah login (bukan `local_user`), internet aktif.
- Row `notifications` ada tapi push tidak masuk:
  - cek env `FIREBASE_SERVICE_ACCOUNT_JSON` di Supabase.
  - cek APNs key untuk iOS.
  - cek permission notifikasi device.
- iOS tetap tidak menerima saat app closed:
  - pastikan capability Push + Background Modes aktif di Xcode project.
