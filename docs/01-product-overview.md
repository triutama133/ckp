# Product Overview

## 1. Tujuan Produk

CoinVlo (dulu Catatan Keuangan Pintar, "CKP") adalah aplikasi keuangan personal yang fokus pada:
- input transaksi cepat (chat, voice, OCR, manual),
- visibilitas kondisi keuangan (dashboard + insight),
- kolaborasi keuangan grup (keluarga/tim),
- mode offline-first agar tetap bisa dipakai saat internet tidak stabil.

## 2. Masalah yang Diselesaikan

Masalah utama pengguna:
- Pencatatan transaksi terlalu ribet dan sering tertunda.
- Data keuangan tersebar di banyak akun/sumber dana.
- Sulit memantau progres goal dan pola pengeluaran.
- Perlu berbagi keuangan dengan pasangan/keluarga.

Solusi CKP:
- Input natural language dan multimodal untuk mengurangi friction.
- Agregasi data di dashboard dengan breakdown periodik.
- Sinkronisasi cloud + realtime untuk shared finance.

## 3. Persona Pengguna

1. Pengguna personal
- Fokus: kontrol cashflow pribadi, monitoring target tabungan.

2. Pasangan/keluarga
- Fokus: pengeluaran bersama, transparansi, dan koordinasi target.

3. Pengguna semi-advanced
- Fokus: memisahkan sumber dana, kategori custom, histori detail, tabungan emas.

## 4. Scope Fitur Saat Ini

- Authentication: email/password, Google sign-in, reset password.
- Transaction capture:
  - Chat NLP,
  - Form manual,
  - OCR struk,
  - Voice input.
- Financial modules:
  - Dashboard,
  - Accounts,
  - Categories,
  - Goals,
  - Transaction history,
  - Gold savings.
- Collaboration:
  - Group,
  - Invite member,
  - Group settings,
  - Shared transaction context.
- Sync & realtime:
  - Auto sync,
  - Manual sync,
  - Pending changes inspection,
  - Realtime subscription + outbox fallback.
- Notifications:
  - Push token registration,
  - Local smart insights.

## 5. Product Principles

1. Local-first
- Penulisan data utama ke SQLite lokal dulu, cloud sebagai sinkronisasi.

2. Security by design
- Cloud access dikontrol RLS Supabase.
- Service role key hanya untuk server-side runtime.

3. Progressive enhancement
- Fitur canggih (FastText native, realtime outbox worker) tidak menghambat core flow jika belum tersedia penuh.

4. Explainable UX
- Parsing berbasis rule + heuristik sehingga perilaku dapat ditelusuri saat debugging.

## 6. Nilai Bisnis

- Meningkatkan frekuensi pencatatan transaksi.
- Mengurangi kehilangan data akibat kondisi offline.
- Mempercepat evaluasi finansial bulanan.
- Memungkinkan model shared finance tanpa membangun backend custom dari nol.
