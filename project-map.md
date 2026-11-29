# DCMS Project Map

## Current implementation — M1.5 source committed, Android verification pending

- `lib/main.dart`: Flutter app bootstrapped by Riverpod.
- `lib/app/app.dart`: `go_router` navigation including `/backup`.
- `lib/core/database/local_database.dart`: SQLite **v3**, owners, locations, chargers, charger_events, charger_photos, asset_counters, migrations.
- `lib/features/chargers/data/charger_repository.dart`: create/edit/read/search, asset IDs, owner/location references and audit.
- `lib/features/chargers/data/asset_catalog_repository.dart`: local owner/location CRUD-lite.
- `lib/features/chargers/data/charger_photo_repository.dart`: app-private charger photo storage and SQLite metadata.
- `lib/features/chargers/presentation/charger_create_screen.dart`: create/edit with owner/location selections.
- `lib/features/chargers/presentation/charger_detail_screen.dart`: charger details, QR and photos.
- `lib/features/chargers/presentation/charger_scan_screen.dart`: offline QR scanner.
- `lib/features/chargers/presentation/charger_list_screen.dart`: inventory and search.
- `lib/features/dashboard/presentation/dashboard_screen.dart`: charger count and entry to backup.
- **NEW** `lib/features/backup/data/dcms_backup_service.dart`: SQLite logical snapshot, ZIP writer, photo SHA-256 checksums, Android document picker export/import, archive validation, staged photos, transactional row replacement.
- **NEW** `lib/features/backup/presentation/backup_screen.dart`: backup/export action, restore preview, irreversible replacement confirmation.
- `docs/m1.5-backup-restore.md`: archive format, storage/security, smoke tests.

## Data flow

UI -> Riverpod -> repositories -> SQLite v3.
Photo picker -> app-private documents/charger_photos -> metadata in SQLite.
QR widget -> `dcms:charger:<uuid>` -> scanner -> repository.
Backup service -> SQL read transaction -> manifest.json + photo files -> ZIP -> Android local document picker.
Restore picker -> archive validation (including hash and expected references) -> fresh photo directory -> one SQLite write transaction -> provider invalidation.

## Package dependencies

- Flutter, flutter_riverpod, go_router, sqflite, uuid, path, path_provider
- image_picker, qr_flutter, mobile_scanner
- **M1.5**: archive, crypto, flutter_file_dialog

## Important constraints and risk controls

- Backup format version 1 / DB schema v3. SQLite rows exported as JSON, not a raw database copy.
- ZIP is **not encrypted or digitally authenticated**. Only use trusted archives; protect exported backups.
- Restore **replaces** records instead of merging them. Confirms with `PULIHKAN`.
- Restored photo files are staged under new paths; old photo files intentionally remain to avoid accidental deletion. Disk cleanup is deferred.
- Limits: ZIP 512 MiB; 10 MiB per photo; manifest 8 MiB.
- SQLite transaction cannot make SQLite+file system one atomic global operation. Test interruption, low-storage, process death and recovery before operational use.
- No cloud backend; external company/customer data requires approval and backup policy review.
- Public GitHub contains **source and documentation only**, never real records or photos.
- Build/analyzer/device tests for M1.5 are pending. Windows Kotlin incremental workaround may be necessary.
- Asset codes are locally allocated; cross-device merge/sync would need globally coordinated identifiers.

## Remaining M1

QR label export/printing; Excel import preview/dedup; operator access and audit attribution; Android OS backup policy/permissions review; rigorous recovery testing. Deployment not approved until acceptance criteria and company policy review pass.

## Change policy

Keep this map updated when modules, dependencies, schema or integration contracts change.
