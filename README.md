# Catatan Keuangan Pintar 💰

[![Flutter](https://img.shields.io/badge/Built%20with-Flutter-02569B?style=for-the-badge&logo=flutter)](https://flutter.dev)
[![Supabase](https://img.shields.io/badge/Backend-Supabase-3ECF8E?style=for-the-badge&logo=supabase)](https://supabase.io)
[![License](https://img.shields.io/badge/License-Private-red?style=for-the-badge)](./LICENSE)

Aplikasi manajemen keuangan pribadi cerdas yang dibangun dengan Flutter, dilengkapi dengan AI untuk input transaksi, dan fitur kolaborasi canggih menggunakan Supabase.

## ✨ Fitur Utama

- **Dashboard Insightful**: Statistik real-time, analisis pengeluaran, dan tracking progress target/goal.
- **Chat Interface Intuitif**: Input transaksi menggunakan bahasa natural (NLP) yang didukung oleh model AI FastText.
- **Input Multi-Modal**:
    - **OCR (Scan Struk)**: Ekstraksi data dari struk belanja menggunakan Google ML Kit.
    - **Voice Input**: Dikte transaksi secara hands-free dengan Speech-to-Text.
    - **Input Manual**: Form lengkap untuk entri transaksi tradisional.
- **Manajemen Finansial Lengkap**:
    - **Goals/Target**: Buat dan lacak target tabungan.
    - **Akun & Sumber Dana**: Kelola banyak akun (Bank, Dompet Digital, Tunai).
    - **Kategori Custom**: Personalisasi kategori pemasukan dan pengeluaran.
- **Smart Notifications**: Dapatkan insight dan pengingat cerdas untuk mengelola keuangan.
- **Kolaborasi Grup (Segera Hadir)**: Fitur berbagi transaksi keuangan dengan keluarga atau tim secara real-time.
- **Privasi Terjamin**: Data tersimpan secara lokal di perangkat (SQLite) dengan opsi sinkronisasi cloud untuk fitur grup.

## 🛠️ Teknologi yang Digunakan

- **Frontend**: Flutter
- **Backend & Realtime**: Supabase
- **Push Notifications**: Firebase Cloud Messaging (FCM)
- **State Management**: Provider, Flutter Hooks
- **Local Database**: SQFlite
- **AI / Machine Learning**:
    - Google ML Kit Text Recognition (OCR)
    - FastText (NLP untuk kategorisasi transaksi)
- **Device Features**: Speech-to-Text, Local Notifications, Image Picker

## 🚀 Memulai Proyek

Untuk menjalankan proyek ini di lingkungan lokal Anda, ikuti langkah-langkah berikut.

### 1. Prasyarat

- Pastikan Anda sudah menginstall [Flutter SDK](https://flutter.dev/docs/get-started/install) (versi 3.8.1 atau lebih baru).
- [Node.js](https://nodejs.org/) (untuk menjalankan skrip di direktori `scripts/` dan `tools/`).
- IDE seperti VS Code atau Android Studio.

### 2. Instalasi

```bash
# 1. Clone repositori ini
git clone <repository-url>

# 2. Masuk ke direktori proyek
cd ckp_temp

# 3. Install dependensi Dart/Flutter
flutter pub get
```

### 3. Konfigurasi Lingkungan

Aplikasi ini memerlukan koneksi ke Supabase dan layanan lainnya.

Ada **dua** file env yang terpisah:

| File | Dipakai oleh | Ikut ter-bundle ke aplikasi? |
|---|---|---|
| `.env.client` | Aplikasi Flutter | **Ya**, jadi hanya boleh berisi nilai publik |
| `.env` | Skrip di `tools/` dan `scripts/` | Tidak |

1.  Konfigurasi aplikasi:
    ```bash
    cp .env.client.example .env.client
    ```
    Isi `SUPABASE_URL` dan `SUPABASE_ANON_KEY` (Supabase > Project Settings > API).
2.  (Opsional) Konfigurasi tooling:
    ```bash
    cp .env.example .env
    ```
    Isi `SUPABASE_SERVICE_ROLE` dan variabel lain yang dibutuhkan skrip.

> ⚠️ Jangan pernah menaruh service-role key, service account Firebase, atau token uji di `.env.client`. Lihat [SECURITY.md](SECURITY.md).

### 4. Setup Spesifik Platform

#### iOS
Tambahkan deskripsi izin penggunaan (permission) di file `ios/Runner/Info.plist`:
```xml
<key>NSCameraUsageDescription</key>
<string>Aplikasi memerlukan akses kamera untuk scan struk.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Aplikasi memerlukan akses galeri untuk memilih foto struk.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Aplikasi memerlukan akses mikrofon untuk voice input.</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>Aplikasi memerlukan akses speech recognition untuk voice input.</string>
```
Setelah itu, jalankan `pod install` di direktori `ios`:
```bash
cd ios
pod install
cd ..
```

### 5. Jalankan Aplikasi
```bash
flutter run
```

## 🗂️ Arsitektur & Struktur Kode

Struktur proyek ini dirancang agar modular dan mudah dikelola:

-   `lib/main.dart`: Titik masuk utama aplikasi.
-   `lib/screens`: Berisi semua UI utama untuk setiap halaman (Dashboard, Chat, dll).
-   `lib/widgets`: Komponen UI yang dapat digunakan kembali (kartu, tombol, chart).
-   `lib/services`: Logika bisnis inti yang terpisah dari UI (misalnya, `DBService`, `OCRService`, `ParserService`).
-   `lib/models`: Struktur data yang digunakan di seluruh aplikasi.
-   `supabase/`: Konfigurasi dan fungsi untuk backend Supabase.
-   `assets/`: Aset statis seperti model ML, data JSON, dan ikon.
-   `scripts/` & `tools/`: Berisi skrip untuk tugas-tugas development (misal: `create_test_users.mjs`).

## 📚 Dokumentasi Teknis

Dokumentasi utama sekarang dipecah agar lebih komprehensif:

Dokumen inti (bahasa Inggris, di root repo):

- [ARCHITECTURE.md](ARCHITECTURE.md): struktur kode, layer, alur sync & realtime
- [DATABASE.md](DATABASE.md): skema SQLite & Supabase, migrasi, kontrak sync
- [CODE_STYLE.md](CODE_STYLE.md): konvensi kode
- [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md): token warna, tipografi, spacing, komponen
- [PRD.md](PRD.md): kebutuhan produk & roadmap
- [SECURITY.md](SECURITY.md): model keamanan & known issues
- [TESTING.md](TESTING.md): cara menjalankan & menulis test

Dokumen pendukung di `docs/`:

- `docs/README.md` (indeks dokumentasi)
- `docs/01-product-overview.md`
- `docs/02-system-architecture.md`
- `docs/03-feature-guide.md` (penjelasan per fitur)
- `docs/04-development-setup.md`
- `docs/05-operations-runbook.md`

## 🎯 Roadmap Pengembangan

-   [x] Skema database lokal (SQLite).
-   [x] Dashboard utama dengan chart.
-   [x] Manajemen Goals & Akun.
-   [x] OCR, Voice Input, dan Smart Notifications.
-   [ ] **Integrasi Penuh**: Menggabungkan OCR & Voice Input ke dalam alur Chat.
-   [ ] **Kolaborasi Grup**: Mengaktifkan fitur grup dengan Supabase Realtime.
-   [ ] **Fitur Tambahan**: Ekspor ke PDF/Excel, transaksi berulang, mode gelap (dark mode), dan backup/restore data.

## 🤝 Kontribusi

Saat ini proyek bersifat privat, namun masukan dan saran sangat kami hargai untuk pengembangan di masa depan. Silakan buat *issue* jika menemukan bug atau memiliki ide fitur.

---
*Dibuat dengan ❤️ menggunakan Flutter.*
