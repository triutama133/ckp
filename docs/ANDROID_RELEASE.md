# Android release (APK / Play Store)

Permanent application ID: `com.hanumapp.ckp`.

> **Firebase & Google Sign-In note:** Before building a release APK/AAB or iOS archive for `com.hanumapp.ckp`, register `com.hanumapp.ckp` in Firebase Console (project `smart-finance-tracker-9cbb7`) for both Android and iOS, add your upload keystore SHA-1/SHA-256 fingerprints, and regenerate `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, and `lib/firebase_options.dart` (via `flutterfire configure`). Otherwise `com.google.gms.google-services` will reject the build because `google-services.json` still targets `com.example.ckp_temp`.

## Build

```bash
scripts/check_client_env.sh            # only public keys may be bundled
flutter build apk --release            # fat APK, all CPU types (~95 MB)
flutter build apk --release --split-per-abi   # smaller, one per CPU (~40 MB arm64)
```

Output: `build/app/outputs/flutter-apk/app-release.apk`
(`app-arm64-v8a-release.apk` for split builds; use this one on modern phones).

Bump `version:` in `pubspec.yaml` (`1.0.1+2`) before each new release; Android
only installs an update when `versionCode` (the number after `+`) is higher.

## Signing

Release builds are signed with the upload key in `android/app/upload-keystore.jks`,
configured by `android/key.properties`. Both are git-ignored.

**Back both files up outside the repo.** Phones refuse to update an app that
is signed with a different key, so losing them means every user must
uninstall (and lose local data) to get the next version.

Without `key.properties` the build falls back to the debug key and prints a
warning. Never distribute that build.

Check which key signed an APK:

```bash
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
~/Library/Android/sdk/build-tools/<version>/apksigner verify --print-certs app-release.apk
```

## Notes

- The main manifest declares `INTERNET` (debug/profile get it automatically,
  release does not). Without it the release app cannot reach Supabase.
- R8 shrinking is on. Test the release build, not only debug, after adding
  plugins: stripped classes only fail in release.
- Android 15+ phones with 16 KB memory pages show a one-time
  "not 16 KB compatible" notice for some native libraries. The app still runs.
  Only Google Play requires fixing it.
- Push notifications on Android work with the existing Firebase config
  (`google-services.json`); no paid account is needed.
- If the build fails with paths like `/Users/<other name>/...`, the `build/`
  folder came from another computer: move `build/app` to the Trash and rebuild.
