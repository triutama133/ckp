# App Icon Assets

## 🎯 Cara Cepat Membuat Icon dari Splash Screen Design

Icon app menggunakan design yang sama dengan splash screen:
- **Icon:** Wallet (dompet) - Material Icons `account_balance_wallet_rounded`
- **Background:** Lingkaran putih
- **Warna wallet:** Biru (primary color)

### Opsi 1: Gunakan Tool Online (TERCEPAT - 5 menit)

1. **Buka:** https://www.appicon.co/ atau https://icon.kitchen/
2. **Upload/Generate:**
   - Pilih "Create from icon library"
   - Cari "wallet" atau gunakan emoji 💰
   - Atau upload gambar wallet PNG sederhana
3. **Customize:**
   - Background: White circle
   - Icon color: #2196F3 (biru)
   - Padding: Medium
4. **Download** semua platform (Android, iOS)
5. **Extract dan copy:**
   - File `app_icon.png` (1024x1024) → simpan di folder ini
   - File `app_icon_foreground.png` (optional untuk adaptive icon) → simpan di folder ini

### Opsi 2: Buat Manual dengan Figma/Canva (15 menit)

1. **Buat canvas 1024x1024px**
2. **Tambahkan lingkaran putih** (diameter ~900px, centered)
3. **Tambahkan icon wallet di tengah:**
   - Download icon wallet dari https://fonts.google.com/icons?icon.query=wallet
   - Atau gunakan emoji 💰 atau 💳
   - Ukuran: ~600px, warna: #2196F3
4. **Export:**
   - `app_icon.png` - Full icon (1024x1024px, PNG)
   - `app_icon_foreground.png` - Hanya layer wallet tanpa background circle (1024x1024px, PNG dengan transparency)

### Opsi 3: Gunakan Icon dari Material Design (PALING MUDAH)

Jika tidak punya waktu:
1. Download icon wallet dari: https://fonts.google.com/icons?icon.query=account+balance+wallet
2. Atau gunakan placeholder icon dulu
3. Nanti bisa diganti dengan design custom

## 📂 File yang Diperlukan

Setelah membuat icon, simpan di folder ini:

1. **app_icon.png** - Icon utama (1024x1024px, PNG)
   - Background: Lingkaran putih
   - Icon: Wallet biru di tengah

2. **app_icon_foreground.png** (Optional) - Layer foreground untuk adaptive icon Android
   - Hanya icon wallet tanpa background
   - PNG dengan transparency (1024x1024px)

## 🚀 Generate Launcher Icons

Setelah file icon tersedia, jalankan:

```bash
flutter pub get
flutter pub run flutter_launcher_icons
```

Icons akan otomatis di-generate untuk semua platform (Android, iOS, Web, Windows, macOS, Linux).

## ✅ Verifikasi

Setelah generate:
- Android: Cek `android/app/src/main/res/mipmap-*/ic_launcher.png`
- iOS: Cek `ios/Runner/Assets.xcassets/AppIcon.appiconset/`
- Rebuild app untuk melihat icon baru

## 📝 Catatan

- Icon saat ini: Default Flutter icon (perlu diganti)
- Design target: Wallet biru dalam lingkaran putih (sama dengan splash screen)
- Ukuran minimum: 1024x1024px (untuk compatibility semua platform)

---

**Status:** ⚠️ Waiting for icon files - silakan pilih salah satu opsi di atas

