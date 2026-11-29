# DCMS Project Map

## Current implementation — M1.4 (source committed; device validation pending)
- `lib/main.dart`: Flutter + Riverpod ProviderScope.
- `lib/app/app.dart`: dark theme, inventory, create, detail, edit and QR scan routes.
- `lib/core/database/local_database.dart`: SQLite schema **v3** with owners, locations, chargers, charger_events, charger_photos and asset counter; v1→v2→v3 migrations. No v4 required for M1.4.
- `lib/features/chargers/data/charger_repository.dart`: list/search by asset/brand/model/serial/owner/location, count, create, detail JOIN with lookup names, update and audit events (`updated`, `ownership_changed`, `location_changed`). Keeps UUID and asset code immutable.
- `lib/features/chargers/data/asset_catalog_repository.dart`: owner/location list and create/reuse by normalized case-insensitive name plus category, UUID catalog IDs.
- `lib/features/chargers/data/charger_photo_repository.dart`: app-private photo storage + SQLite metadata.
- `lib/features/chargers/presentation/charger_list_screen.dart`: searchable inventory; owner/location summary; QR scanner entry.
- `lib/features/chargers/presentation/charger_create_screen.dart`: creation and editing; owner/location selectors and add-dialogs.
- `lib/features/chargers/presentation/charger_detail_screen.dart`: specs, owner/location names and categories, QR, gallery, camera/gallery upload.
- `lib/features/chargers/presentation/charger_scan_screen.dart`: local QR UUID lookup.
- `lib/features/dashboard/presentation/dashboard_screen.dart`: charger count.
- `docs/m1.3-test-plan.md`, `docs/m1.4-test-plan.md`: device checks and caveats.

## Data flow
Flutter UI -> Riverpod -> ChargerRepository / AssetCatalogRepository / ChargerPhotoRepository -> LocalDatabase -> SQLite.
`owners.id` and `locations.id` are optional foreign keys from `chargers` (enforced by SQLite).
Owner/location are separate from operational status and work orders.
Image picker -> app-private documents folder; QR widget -> `dcms:charger:<uuid>` -> scanner -> charger detail.

## M1 remaining
- Printable/exportable QR asset labels.
- Reliable backup/restore of SQLite **and** photo files before using operational data.
- Excel import with mapping/preview/deduplication.
- Operator attribution/roles, security and Android system-backup policy.
- QA: Flutter analyze, Android tests, data persistence tests, migration and recovery tests.

## Constraints
- Source changes are committed but **not verified** by local Flutter analyzer or Android build from this environment.
- Prior Kotlin incremental cache workaround may remain necessary on Windows systems with project and Pub Cache on different drives.
- Single-device pilot, no active cloud or authenticated multiuser access.
- Public repo holds code/docs only. Customer/company data, local database, backups and photographs must not be committed.
- Asset codes are monotonic on one database, not globally unique across devices without future coordination.

## Change policy
Keep this map updated for modules, database schema, integration interfaces and change impacts.
