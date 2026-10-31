# Dokumentasi CKP

Dokumentasi proyek dipecah menjadi beberapa bagian agar lebih komprehensif dan mudah dipelihara.

## Daftar Dokumen Utama

1. `docs/01-product-overview.md`
   - Konteks produk, value proposition, persona pengguna, dan ruang lingkup.

2. `docs/02-system-architecture.md`
   - Arsitektur teknis end-to-end (Flutter, SQLite, Supabase, Realtime, Edge Functions).

3. `docs/03-feature-guide.md`
   - Penjelasan setiap fitur utama, alur user, komponen kode, data yang dipakai, dan catatan edge case.

4. `docs/04-development-setup.md`
   - Panduan setup lokal, konfigurasi environment, build/run, dan test.

5. `docs/05-operations-runbook.md`
   - Panduan operasi harian, sync/realtime runbook, troubleshooting, checklist verifikasi release.

6. `docs/06-vps-migration-guide.md`
   - Panduan migrasi bertahap dari Supabase-managed ke deployment service + database di VPS.

7. `docs/07-fcm-setup.md`
   - Setup FCM end-to-end (Firebase, Supabase Edge Function `send_push`, iOS capability, verifikasi).

8. `docs/08-final-audit-2026-02-15.md`
   - Audit kondisi final hari ini: status fitur, known gaps, penilaian MVP, dan nilai pembeda.

## Dokumen Legacy

Dokumen lain di folder `docs/` tetap dipertahankan sebagai referensi historis (migration SQL, fix notes, setup spesifik), namun referensi utama untuk onboarding tim sekarang adalah 8 dokumen di atas.

Catatan implementasi/fix lama yang sebelumnya ada di root repo dipindahkan ke `docs/archive/`.
