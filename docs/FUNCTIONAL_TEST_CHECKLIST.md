# Checklist Pengujian Fungsional Aplikasi CKP

> **Status**: Dokumen ini berisi checklist lengkap untuk menguji semua fungsi aplikasi.
> **Terakhir Diperbarui**: 12 Februari 2026

---

## 🔐 1. AUTENTIKASI & AKUN

### 1.1 Registrasi
- [ ] **Registrasi email/password baru**
  - Buka app → Register
  - Isi email baru, password min 6 karakter, nama lengkap
  - Submit → Harus terkirim email konfirmasi
  - Cek inbox/spam → klik link konfirmasi
  - Status: ✅ Berhasil / ❌ Gagal dengan error: ___

- [ ] **Registrasi dengan Google Sign-In**
  - Buka Register → pilih "Sign in with Google"
  - Login dengan akun Google
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Validasi: Email sudah terdaftar**
  - Coba register dengan email yang sudah ada
  - Harus muncul error "Email sudah terdaftar"
  - Status: ✅ Berhasil / ❌ Gagal

### 1.2 Login
- [ ] **Login dengan email/password**
  - Masukkan kredensial yang benar
  - Status: ✅ Berhasil masuk / ❌ Gagal

- [ ] **Login dengan Google**
  - Pilih akun Google yang sudah terdaftar
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Login gagal: Kredensial salah**
  - Coba password salah
  - Harus muncul error "Email/password salah"
  - Status: ✅ Berhasil / ❌ Gagal

### 1.3 Lupa Password / Reset Password
- [ ] **Kirim email reset password**
  - Login screen → "Lupa Password?"
  - Masukkan email terdaftar → Submit
  - Cek inbox → harus ada email reset dari Supabase
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Deep-link reset password**
  - Klik link dari email → app harus terbuka ke Reset Password screen
  - Masukkan password baru (min 6 karakter) → Submit
  - Harus redirect ke Login screen
  - Login dengan password baru → berhasil
  - Status: ✅ Berhasil / ❌ Gagal

### 1.4 Logout & Guard
- [ ] **Logout tanpa perubahan pending**
  - Home → More → Logout
  - Konfirmasi logout
  - Harus kembali ke Login screen, data local terhapus
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Logout dengan perubahan pending** (PENTING!)
  - Buat transaksi baru, jangan sync manual
  - Home → More → Logout
  - Harus muncul dialog: "Perubahan belum tersimpan... Sinkron sekarang / Logout saja / Batal"
  - Pilih "Sinkron sekarang" → sync harus jalan, lalu logout
  - Status: ✅ Berhasil / ❌ Gagal

---

## 🔄 2. SINKRONISASI DATA

### 2.1 Sync Awal (Initial Sync)
- [ ] **Sync saat app pertama kali dibuka setelah login**
  - Login → Home screen load
  - Harus otomatis sync (cek console/log: "✅ Home screen initial sync completed")
  - Status: ✅ Berhasil / ❌ Gagal

### 2.2 Manual Sync
- [ ] **Force Full Sync**
  - More → Sinkronisasi → "Force Full Sync"
  - Harus reset `sync_last_at` → sync semua data dari awal
  - Cek: data dari cloud muncul di local
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Sync All dari Settings**
  - More → Sinkronisasi → "Sync All"
  - Progress indicator muncul → selesai
  - Status: ✅ Berhasil / ❌ Gagal

### 2.3 Auto-Sync
- [ ] **Auto-sync setiap interval (5 menit)**
  - Biarkan app terbuka > 5 menit
  - Cek console: harus ada log auto-sync
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Auto-sync setelah tambah transaksi**
  - Tambah transaksi via chat/manual
  - Harus trigger auto-sync (cek Supabase dashboard: transaksi muncul)
  - Status: ✅ Berhasil / ❌ Gagal

### 2.4 Pending Local Changes
- [ ] **Lihat pending changes**
  - More → Sinkronisasi → "Pending Local Changes"
  - Harus muncul daftar tabel dengan jumlah pending changes
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Sync pending changes**
  - Di screen "Pending Local Changes" → "Sync All"
  - Setelah sync, jumlah pending harus jadi 0
  - Status: ✅ Berhasil / ❌ Gagal

### 2.5 Offline-First & Conflict Handling
- [ ] **Buat data offline, sync saat online**
  - Matikan wifi/data → buat transaksi
  - Nyalakan koneksi → sync manual
  - Data harus muncul di Supabase
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Conflict: Last-write-wins**
  - 2 device dengan user sama
  - Device A & B buat transaksi berbeda offline
  - Sync device A → lalu device B
  - Kedua transaksi harus ada (cek version/updatedAt)
  - Status: ✅ Berhasil / ❌ Gagal

---

## 👥 3. GROUP & INVITE FLOWS

### 3.1 Buat Group
- [ ] **Buat group baru**
  - Chat → kebawah → "Buat Group"
  - Nama: "Test Keluarga", emoji: 🏠
  - Submit → harus muncul di Chat list
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Verifikasi group di Supabase**
  - Buka Supabase dashboard → tabel `groups`
  - Cari group "Test Keluarga" → `created_by` harus = auth.uid() user
  - Status: ✅ Berhasil / ❌ Gagal

### 3.2 Invite by Email (KRITIS!)
- [ ] **Invite user lain via email**
  - Buka group settings → "Undang via Email"
  - Masukkan email user lain yang sudah terdaftar
  - Submit → harus berhasil (tidak ada error RLS 42501)
  - Status: ✅ Berhasil / ❌ Gagal dengan error: ___

- [ ] **Verifikasi invite di Supabase**
  - Tabel `group_members` → cari row dengan `status='invited'` dan `user_id` = invitee
  - Harus ada 1 row
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Notifikasi invite terkirim**
  - Tabel `notifications` → cari notif untuk invitee dengan `type='group_invite'`
  - Status: ✅ Berhasil / ❌ Gagal

### 3.3 Accept Invite (User yang Diundang)
- [ ] **In-app invite acceptance handler**
  - Login sebagai user yang diundang
  - Saat home screen load → harus muncul dialog "Undangan Grup"
  - Pilih "Terima" → `group_members.status` harus jadi `'accepted'`
  - Status: ✅ Berhasil / ❌ Gagal dengan error: ___

- [ ] **Verifikasi membership**
  - Tabel `group_members` → row invitee harus `status='accepted'` dan `joined_at` terisi
  - Group harus muncul di Chat list user invitee
  - Status: ✅ Berhasil / ❌ Gagal

### 3.4 Token-Based Invite
- [ ] **Generate invite token**
  - Group settings → "Buat Invite"
  - Token harus disalin ke clipboard
  - Cek tabel `group_invites` → token harus ada
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Accept via token**
  - User lain → Chat → "Terima Invite"
  - Paste token → Submit
  - Harus berhasil insert `group_members` row dan mark `group_invites.usedAt`
  - Status: ✅ Berhasil / ❌ Gagal dengan error: ___

### 3.5 Member Management
- [ ] **Promote member ke admin**
  - Group settings → Members → pilih member → "Promote to Admin"
  - `group_members.role` harus jadi `'admin'`
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Remove member (admin/owner)**
  - Group settings → Members → pilih member → "Remove"
  - Row `group_members` harus dihapus atau `deletedAt` terisi
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Transfer ownership**
  - Group settings → pilih admin → "Transfer Ownership"
  - Owner lama jadi admin, owner baru jadi owner
  - Status: ✅ Berhasil / ❌ Gagal

### 3.6 Delete Group
- [ ] **Delete group (owner only)**
  - Group settings → "Delete Group"
  - Group harus hilang dari Chat list
  - Tabel `groups.deletedAt` harus terisi
  - Status: ✅ Berhasil / ❌ Gagal

---

## 💬 4. CHAT & PARSER (TRANSAKSI)

### 4.1 Chat Sederhana (Single Transaction)
- [ ] **Chat: "Gaji 4jt ke BRI"**
  - Ketik chat text → kirim
  - Parser harus deteksi: type=income, amount=4000000, account=BRI (auto-create jika belum ada)
  - Jika confidence ≥ 0.75 → auto-save
  - Jika confidence < 0.75 → tampil prompt konfirmasi
  - Status: ✅ Auto-save / ✅ Prompt / ❌ Gagal

- [ ] **Chat: "Bayar listrik 200rb"**
  - Parser: type=expense, amount=200000, category=Listrik (atau default)
  - Transaksi harus tersimpan
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Chat: "Transfer 500rb dari BCA ke Mandiri"**
  - Parser: type=transfer, 2 transaksi (expense BCA, income Mandiri)
  - Status: ✅ Berhasil / ❌ Gagal

### 4.2 Voice Input
- [ ] **Voice: "Makan siang 50ribu"**
  - Tekan mic → ucapkan
  - Setelah 5 detik → auto-save prompt dengan countdown
  - Bisa cancel atau confirm
  - Status: ✅ Berhasil / ❌ Gagal

### 4.3 OCR (Scan Struk)
- [ ] **Scan struk dari kamera**
  - Tekan icon kamera → ambil foto struk
  - OCR extract text → parser
  - Auto-save prompt muncul (5s countdown)
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Scan dari galeri**
  - Pilih image dari gallery → OCR → parser
  - Status: ✅ Berhasil / ❌ Gagal

### 4.4 Group Chat & Group Transactions
- [ ] **Chat dalam group**
  - Buka group chat → "Beli sayuran 100rb"
  - Parser harus passing `groupId` → transaksi tersimpan dengan `groupId`
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Verifikasi scoping (account/category)**
  - Transaksi group hanya muncul di group itu
  - Transaksi personal tidak muncul di group chat
  - Status: ✅ Berhasil / ❌ Gagal

### 4.5 Parser Auto-Create Account
- [ ] **Chat: "Gaji 5jt ke Jenius"** (akun "Jenius" belum ada)
  - Parser harus auto-create account "Jenius" dengan balance=5jt
  - Cek Accounts → "Jenius" harus muncul
  - Status: ✅ Berhasil / ❌ Gagal

### 4.6 Confirmation & Edit Dialog
- [ ] **Edit transaksi di confirmation dialog**
  - Setelah parser prompt → klik "Edit"
  - Ubah amount/category → Save
  - Transaksi harus tersimpan dengan data yang diedit
  - Status: ✅ Berhasil / ❌ Gagal

---

## 🏦 5. ACCOUNT MANAGEMENT

### 5.1 Buat Account Manual
- [ ] **Buat account personal baru**
  - More → Akun & Sumber Dana → +
  - Nama: "Dompet Cash", type: Cash, balance: 500.000
  - Submit → harus muncul di list
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Buat virtual saving account**
  - Pilih parent account (misal BCA)
  - Nama: "Tabungan Liburan", type: Saving, target: 5jt
  - Status: ✅ Berhasil / ❌ Gagal

### 5.2 Edit & Delete Account
- [ ] **Edit account balance**
  - Pilih account → edit → ubah balance
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Delete account**
  - Account tanpa transaksi → delete
  - Harus hilang dari list
  - Status: ✅ Berhasil / ❌ Gagal

### 5.3 Group Account (Shared)
- [ ] **Buat group account (hanya owner/admin)**
  - Di dalam group → buat account "Kas Keluarga"
  - `groupId` harus terisi
  - Status: ✅ Berhasil / ❌ Gagal

---

## 📊 6. KATEGORI

### 6.1 Kategori Bawaan (Global)
- [ ] **Verifikasi kategori default**
  - More → Kategori
  - Harus ada: "Makanan & Minuman", "Transport", "Belanja", "Tagihan", dll.
  - Status: ✅ Berhasil / ❌ Gagal

### 6.2 Tambah Kategori Custom
- [ ] **Buat kategori personal**
  - Kategori → + → Nama: "Hobi", type: Expense, emoji: 🎨
  - Submit → muncul di list
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Buat kategori scoped ke account**
  - Pilih parent account → buat kategori khusus account
  - Status: ✅ Berhasil / ❌ Gagal

### 6.3 Edit & Delete Kategori
- [ ] **Edit kategori**
  - Pilih kategori → edit nama/emoji
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Delete kategori (yang tidak dipakai)**
  - Delete kategori tanpa transaksi
  - Status: ✅ Berhasil / ❌ Gagal

---

## 📈 7. TRANSAKSI & RIWAYAT

### 7.1 Manual Transaction
- [ ] **Tambah transaksi manual (expense)**
  - Home → More → Transaksi Manual
  - Type: Expense, amount: 150.000, category: Makanan, account: BCA
  - Submit → transaksi tersimpan
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Tambah income manual**
  - Type: Income, amount: 1.000.000, category: Gaji
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Tambah transfer**
  - Type: Transfer, from: BCA, to: Mandiri, amount: 500.000
  - Harus buat 2 transaksi (expense & income)
  - Status: ✅ Berhasil / ❌ Gagal

### 7.2 Riwayat & Edit Transaksi
- [ ] **Lihat riwayat transaksi bulanan**
  - More → Riwayat Transaksi
  - Filter bulan tertentu → list transaksi muncul
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Edit transaksi**
  - Pilih transaksi → Edit
  - Ubah amount/category → Save
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Delete transaksi**
  - Pilih transaksi → Delete
  - `deletedAt` harus terisi, transaksi hilang dari list
  - Status: ✅ Berhasil / ❌ Gagal

---

## 🎯 8. GOALS & TABUNGAN EMAS

### 8.1 Buat Goal
- [ ] **Tambah goal baru**
  - More → Target & Goals → +
  - Nama: "Beli Laptop", target: 10jt, deadline: 3 bulan
  - Submit → muncul di list
  - Status: ✅ Berhasil / ❌ Gagal

### 8.2 Gold Savings
- [ ] **Tambah tabungan emas fisik**
  - More → Tabungan Emas → + Fisik
  - Gram: 5, harga/gram: 1.000.000
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Tambah cicilan emas**
  - + Cicilan → gram: 10, tenor: 12 bulan
  - Status: ✅ Berhasil / ❌ Gagal

---

## 📲 9. NOTIFIKASI & INSIGHTS

### 9.1 Push Notifications
- [ ] **FCM token registration**
  - Saat pertama install → allow notif permission
  - FCM token harus tersimpan di Supabase `users.fcm_token`
  - Status: ✅ Berhasil / ❌ Gagal

### 9.2 Smart Notifications (Local)
- [ ] **Daily/weekly insights**
  - More → Notifikasi → list insights
  - Harus ada notif spending warning, saving tips, dll.
  - Status: ✅ Berhasil / ❌ Gagal

---

## 🔧 10. BUILD & DEPLOYMENT

### 10.1 Android Build
- [ ] **Debug APK**
  ```bash
  flutter build apk --debug
  ```
  - Build berhasil tanpa error
  - Install di device → app berjalan
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **Release APK**
  ```bash
  flutter build apk --release
  ```
  - Build berhasil, minify enabled
  - Install di device → test semua fitur
  - Status: ✅ Berhasil / ❌ Gagal

### 10.2 iOS Build
- [ ] **iOS Debug**
  ```bash
  flutter build ios --debug
  ```
  - Build berhasil
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **iOS Release**
  ```bash
  flutter build ios --release
  ```
  - Status: ✅ Berhasil / ❌ Gagal

---

## 🛡️ 11. SUPABASE RLS POLICIES

### 11.1 Groups RLS
- [ ] **User dapat buat group (created_by = auth.uid())**
  - Buat group → harus berhasil
  - Status: ✅ Berhasil / ❌ Error 42501

### 11.2 Group Members RLS (KRITIS!)
- [ ] **Owner/admin dapat invite (INSERT group_members)**
  - Sudah ditest di section 3.2
  - Status: ✅ Berhasil / ❌ Error 42501

- [ ] **Invitee dapat accept (UPDATE own row)**
  - Sudah ditest di section 3.3
  - Status: ✅ Berhasil / ❌ Error 42501

- [ ] **User dapat insert own membership (token accept)**
  - Sudah ditest di section 3.4
  - Status: ✅ Berhasil / ❌ Error 42501

- [ ] **Admin dapat delete members**
  - Sudah ditest di section 3.5
  - Status: ✅ Berhasil / ❌ Error 42501

### 11.3 Transactions RLS
- [ ] **User dapat query own transactions (user_id = auth.uid())**
  - Dashboard/riwayat → list transaksi muncul
  - Status: ✅ Berhasil / ❌ Gagal

- [ ] **User dalam group dapat query group transactions**
  - Group chat → list transaksi group muncul
  - Status: ✅ Berhasil / ❌ Gagal

---

## 📋 12. EDGE CASES & ERROR HANDLING

### 12.1 Network Errors
- [ ] **API timeout handling**
  - Matikan server/slow network → sync
  - Harus ada error message user-friendly
  - Status: ✅ Berhasil / ❌ Gagal

### 12.2 Validation Errors
- [ ] **Empty fields**
  - Form dengan field kosong → submit
  - Harus muncul validation error
  - Status: ✅ Berhasil / ❌ Gagal

### 12.3 Concurrency
- [ ] **Simultaneous sync dari 2 device**
  - 2 device login user sama → edit data berbeda → sync bersamaan
  - Tidak ada crash, data merge dengan last-write-wins
  - Status: ✅ Berhasil / ❌ Gagal

---

## ✅ RINGKASAN HASIL

### Status Keseluruhan
- **Total Test Cases**: ___
- **Passed**: ___
- **Failed**: ___
- **Blocked/Skipped**: ___

### Issues Kritis yang Ditemukan
1. ___
2. ___
3. ___

### Rekomendasi Next Steps
1. ___
2. ___
3. ___

---

## 📝 Catatan Tambahan

- **Environment**: ___
- **Supabase Project**: ___
- **Device/Emulator**: ___
- **Flutter Version**: ___
- **Test Date**: ___
- **Tester**: ___

