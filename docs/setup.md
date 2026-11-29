# DCMS Android development setup

## M3.1 — Inspeksi, Reparasi, Komponen dan Pengadaan

Fitur terbaru menggunakan Supabase Workshop (bukan SQLite legacy). Masuk menggunakan akun Supabase Auth. Dari detail charger buka **Inspeksi, Kesiapan & Perbaikan**. Dari Dashboard buka **Komponen, Stok & Pengadaan** serta **Periksa Antrean Operasi Cloud**.

Saat jaringan terputus ketika melakukan workflow, aplikasi menyimpan permintaan M3 di `dcms_workflow_outbox.db` agar dapat dicoba lagi dengan `operation_id` yang sama setelah online. Perintah itu belum final sampai Supabase mengonfirmasi. Untuk menjaga integritas, **jangan mencatat transfer/penerimaan baru sebagai pengganti request gagal** sebelum memeriksa pending operations. Charger utama, foto, import Excel, serta sinkronisasi dua arah penuh masih memerlukan koneksi internet.

Lihat [M3 operational modules and acceptance tests](m3-workshop-workflows.md) untuk langkah pengujian dan batas produksi.

## Current setup — Supabase-primary M2.4

DCMS main inventory now operates on Supabase for builds with a valid DCMS publishable key. Earlier M1/M2.1 local-only instructions further below are **historical** and should not be used for new production registrations.

```powershell
cd D:\MyProject\DCMS
git pull origin main
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run --dart-define-from-file=dcms.local.json
```

Copy `cloud-config.example.json` to `dcms.local.json`, then insert the project's **publishable** key. Never put `sb_secret_` or `service_role` credentials into the app. Supabase login, active Workshop organization membership and internet access are required for cloud CRUD.

If this Android phone contains historical SQLite charger records, **do not uninstall or wipe it**. Run `Dashboard → Migrasikan Database Lokal Lama` and complete ZIP backup, snapshot/photo transfer and verification before treating the cutover as complete. The backup ZIP is unencrypted and is **not a backup of cloud data**. See [M2.4 cutover instructions](m2.4-supabase-cutover.md). The application currently has no automatic offline-sync queue.

## Prerequisites
- Flutter SDK and Android SDK / Android Studio
- Dart SDK 3.6+ per project pubspec; update Flutter SDK as needed
- Android compileSdk >= 34 for mobile_scanner 6.0.x

## First-time setup
```powershell
git clone https://github.com/sandiid/DCMS.git
cd DCMS
flutter create --platforms=android .
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run
```

If you already cloned:
```powershell
cd DCMS
git pull origin main
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run
```
Generate Android platform files only if missing. Review generated files before replacing any local customization.

## Current features
- Dashboard showing local charger count
- Charger registration and read-only inventory search
- Charger details and edit (asset UUID/asset code immutable)
- QR display and offline camera scan
- Multiple locally stored charger photos from camera/gallery
- Local ZIP backup and restore from Android document picker; contains database rows and photos
- Multi-charger QR label selection; preview, save PDF and print 18 labels per A4 sheet
- XLSX charger import: choose worksheet, map columns, preview duplicate/invalid rows and confirm atomic batch
- Local operator selection and attributed charger audit history (not authenticated access control)

## Critical Android data privacy
Before entering real company/customer data, obtain company permission and review the generated Android manifest:
- Inside the `<application>` element of `android/app/src/main/AndroidManifest.xml`, set `android:allowBackup="false"`.
- For Android 12 and above also review data extraction rules and device-transfer settings; Android's default OS backup policies are not necessarily equivalent to app-level "local-only" intent.
- Photos live in private application documents and may be deleted on uninstall or clearing app data.
- Database + photo ZIP backup/restore source has been implemented but **has not passed device restoration testing**. Do not treat this version as safe for real records yet.
- Never commit real charger/customer photos, local SQLite DB or backups to this public repository.

## M2.1 Flutter Supabase Cloud Login

See [m2.1-flutter-supabase-auth.md](m2.1-flutter-supabase-auth.md) for the full setup. Copy `cloud-config.example.json` to `dcms.local.json`, replace `SUPABASE_PUBLISHABLE_KEY` with the publishable key from the DCMS Supabase dashboard, and run `flutter run --dart-define-from-file=dcms.local.json`. Keep `dcms.local.json` out of Git. Verify Android release `INTERNET` permission in the locally generated manifest.

Only authentication and read-only cloud membership/inventory inspection are enabled. The existing charger CRUD/QR/photos and backups remain SQLite v4; no automatic migration or sync is active.

## M1.8 Operators and Audit Trail
See [m1.8-operators-audit.md](m1.8-operators-audit.md). Create/select a local operator on Dashboard before recording charger mutations. Existing SQLite v3 data migrates to v4 without uninstalling. Role labels are not secure permissions.

## M1.7 Excel import
See [m1.7-excel-import.md](m1.7-excel-import.md). This module requires Dart SDK 3.6+ and uses an archive-4-compatible Excel parser. Run `flutter --version` to check your installed SDK. Use synthetic spreadsheets only until restore and import validation are complete.

## M1.6 Bulk QR labels
See [m1.6-qr-labels.md](m1.6-qr-labels.md) for fixed A4 layout, multi-select, saving PDF and physical print/scan checks. Print A4 portrait at 100% (Actual Size), not Fit to page.

## M1.5 Backup & Restore
See [m1.5-backup-restore.md](m1.5-backup-restore.md) for archive details and restoration tests. ZIP backups are unencrypted; store them only where company policy allows.

## M1.3 test plan
See [m1.3-test-plan.md](m1.3-test-plan.md) for detailed smoke tests.

## Known limitations
Build/analyze and physical Android tests have not been performed by assistant.
The project is single-device local-first; no cloud or authenticated multi-user permission enforcement yet. Backup/restore must be verified via a full on-device round-trip before operational use.
