# ✅ App Icon & Name Updated

## 📱 Nama App Sudah Diupdate

Nama aplikasi sudah diganti menjadi **"Catatan Keuangan Pintar"** di semua platform:

- ✅ **Android:** `AndroidManifest.xml` → `android:label="Catatan Keuangan Pintar"`
- ✅ **iOS:** `Info.plist` → `CFBundleDisplayName` dan `CFBundleName` → "Catatan Keuangan Pintar"
- ✅ **App Title (Flutter):** Sudah ada di `main.dart` → `title: 'Catatan Keuangan Pintar'`

Nama baru akan muncul setelah rebuild app.

---

## 🎨 Icon App - Langkah Selanjutnya

Icon app masih menggunakan default Flutter. Untuk ganti dengan icon wallet (sesuai splash screen):

### 🚀 Cara Tercepat (5 menit)

1. **Buka:** https://icon.kitchen/
2. **Pilih Icon:**
   - Search "wallet" di icon library
   - Atau gunakan emoji 💰
3. **Customize:**
   - Background shape: Circle
   - Background color: White (#FFFFFF)
   - Icon color: Blue (#2196F3)
   - Padding: 20-25%
4. **Generate & Download:**
   - Pilih "All Platforms"
   - Download ZIP file
5. **Extract & Copy:**
   ```bash
   # Extract ZIP, lalu copy file utama
   cp app_icon.png /Users/a/Documents/Project/ckp_temp/assets/icon/
   ```

6. **Generate Launcher Icons:**
   ```bash
   cd /Users/a/Documents/Project/ckp_temp
   flutter pub run flutter_launcher_icons
   ```

7. **Rebuild App:**
   ```bash
   flutter clean
   flutter run
   ```

---

### 🎯 Atau: Buat Icon Manual

Jika mau design sendiri:

**Spesifikasi Icon:**
- Format: PNG, 1024x1024px
- Background: Lingkaran putih
- Icon: Wallet biru (#2196F3) di tengah
- Style: Sama dengan splash screen → `Icons.account_balance_wallet_rounded`

**Tools yang bisa dipakai:**
- Figma: https://figma.com
- Canva: https://canva.com
- Photoshop / GIMP
- Icon generators online

**Simpan sebagai:**
- `assets/icon/app_icon.png` (wajib)
- `assets/icon/app_icon_foreground.png` (optional - untuk adaptive icon Android)

Setelah itu jalankan:
```bash
flutter pub run flutter_launcher_icons
```

---

## 📋 Checklist

- [x] ✅ Nama app diganti ke "Catatan Keuangan Pintar"
- [x] ✅ Konfigurasi `flutter_launcher_icons.yaml` sudah ada
- [ ] ⏳ **TODO:** Buat/upload file `app_icon.png` ke `assets/icon/`
- [ ] ⏳ **TODO:** Jalankan `flutter pub run flutter_launcher_icons`
- [ ] ⏳ **TODO:** Rebuild app untuk lihat icon & nama baru

---

## 🔍 Verifikasi Hasil

Setelah selesai, cek:

1. **Nama App:**
   - Di home screen/launcher → "Catatan Keuangan Pintar"
   - Di app switcher → "Catatan Keuangan Pintar"

2. **Icon App:**
   - Di home screen → Icon wallet dalam lingkaran putih
   - Konsisten dengan design splash screen

3. **File yang Ter-generate:**
   - Android: `android/app/src/main/res/mipmap-*/ic_launcher.png`
   - iOS: `ios/Runner/Assets.xcassets/AppIcon.appiconset/`

---

## 💡 Tips

- **Icon guidelines:** Lihat detail di [assets/icon/README.md](assets/icon/README.md)
- **Quick test:** Setelah generate icon, uninstall app lama dulu sebelum install yang baru untuk memastikan icon ter-update
- **Platform-specific:** Icon akan otomatis di-adapt untuk setiap platform (rounded corner di iOS, adaptive icon di Android)

---

## ⚠️ Troubleshooting

**Jika icon tidak berubah setelah rebuild:**
```bash
flutter clean
flutter pub get
flutter pub run flutter_launcher_icons
flutter run
```

**Jika masih pakai default Flutter icon:**
- Pastikan file `app_icon.png` ada di `assets/icon/`
- Cek ukuran file minimal 1024x1024px
- Re-run `flutter pub run flutter_launcher_icons`

---

**Status:** ✅ Nama app selesai | ⏳ Menunggu icon file
**Next:** Upload/buat `app_icon.png` → Generate icons → Rebuild
