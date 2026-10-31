# Development Setup

## 1. Prasyarat

- Flutter SDK `>= 3.8.1`
- Xcode (untuk iOS), Android Studio/SDK (untuk Android)
- Node.js + npm
- Python 3 (untuk tools tertentu)

Cek cepat:
```bash
flutter --version
flutter doctor
node --version
python3 --version
```

## 2. Instalasi Project

```bash
# di root repo
flutter pub get
npm install
```

Opsional untuk tools Python:
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r tools/fasttext/requirements.txt
pip install supabase python-dotenv
```

## 3. Konfigurasi Environment

Aplikasi membaca `.env.client` (ikut ter-bundle ke APK/IPA, **hanya nilai publik**):
```bash
cp .env.client.example .env.client
```
```env
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_ANON_KEY=your-anon-key
ENABLE_CLIENT_REALTIME_WORKER=false
```

Skrip di `tools/` dan `scripts/` membaca `.env` (tidak ter-bundle):
```bash
cp .env.example .env
```
```env
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_SERVICE_ROLE=your-service-role-key
POLL_INTERVAL_MS=2000
```

Catatan:
- `SUPABASE_URL` dan `SUPABASE_ANON_KEY` wajib untuk Flutter app.
- `SUPABASE_SERVICE_ROLE` hanya untuk tools/worker server side.

## 4. Setup Supabase

Ikuti urutan umum berikut:
1. Buat project Supabase.
2. Aktifkan provider auth yang dibutuhkan (email, Google).
3. Terapkan schema/migration SQL (lihat dokumen migration di `docs/`).
4. Terapkan RLS policies.
5. Enable Realtime untuk tabel target.

Referensi:
- `docs/supabase_setup.md`
- `docs/supabase_design.md`
- `docs/google_signin_setup.md`
- `docs/realtime_setup.md`

## 5. Setup Edge Functions

Fungsi penting:
- `realtime-outbox-worker`
- `send_push`

Referensi deployment:
- `docs/EDGE_FUNCTION_SETUP.md`
- `docs/REALTIME_WORKER_SETUP.md`

## 6. Konfigurasi Mobile Platform

### iOS
- Pastikan permission di `ios/Runner/Info.plist`:
  - camera,
  - photo library,
  - microphone,
  - speech recognition.
- Jalankan:
```bash
cd ios && pod install && cd ..
```

### Android
- Verifikasi permission di `android/app/src/main/AndroidManifest.xml`.
- Pastikan konfigurasi Firebase jika push diaktifkan.

## 7. Menjalankan Aplikasi

```bash
flutter run
```

Menjalankan per platform:
```bash
flutter run -d ios
flutter run -d android
flutter run -d chrome
```

## 8. Menjalankan Test

```bash
flutter test
```

Catatan:
- `test/widget_test.dart` masih template default; belum representatif untuk regression testing fitur utama.

## 9. Menjalankan Script Pendukung

### Realtime test
```bash
node scripts/realtime_test.mjs
```

### Worker lokal (fallback)
```bash
npm run start:worker
```

### Tools Supabase Python
```bash
python tools/test_supabase_query.py
python tools/populate_test_data.py
```

### FastText training
```bash
python tools/fasttext/train_fasttext.py --db /path/to/catatan_keuangan.db --out ./models
```

## 10. Struktur File Kunci

- App entry: `lib/main.dart`
- Local DB + models: `lib/services/db_service.dart`
- Auth: `lib/services/auth_service.dart`
- Sync: `lib/services/sync_service.dart`
- Realtime: `lib/services/realtime_sync_service.dart`
- Chat parser: `lib/services/parser_service.dart`
- Edge functions: `supabase/functions/`

## 11. Checklist Setup Selesai

- `.env.client` terisi benar (dan tidak berisi key privileged).
- `flutter pub get` sukses.
- `flutter run` sukses ke minimal 1 device/emulator.
- Login berhasil.
- Bisa create transaksi dan muncul di riwayat.
- Sync manual berhasil tanpa error fatal.
- Realtime antar dua user (jika environment siap) terverifikasi.
