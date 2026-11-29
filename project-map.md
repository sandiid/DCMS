# DCMS Project Map

## Current implementation — M1.6 (source committed; Android/PDF QA pending)

- App: lib/main.dart bootstraps Riverpod; lib/app/app.dart defines dashboard, inventory, charger creation/detail/edit, scan, backup and /chargers/labels routes.
- Database: lib/core/database/local_database.dart uses SQLite v3; no schema migration in M1.6.
- Charger data: lib/features/chargers/data/charger_repository.dart handles persistent charger IDs, CRUD-lite and search.
- Owner/location: lib/features/chargers/data/asset_catalog_repository.dart and owner/location selectors.
- Photos: lib/features/chargers/data/charger_photo_repository.dart and detail screen use private app storage.
- Backup: lib/features/backup/data/dcms_backup_service.dart and backup_screen.dart provide ZIP export/restore (device QA outstanding).
- Scanner: charger_scan_screen.dart reads dcms:charger:<uuid> and looks up local DB.

## New M1.6 — Bulk QR label printing

- lib/features/chargers/domain/qr_label_document.dart: fixed A4 portrait 3 columns x 6 rows, 18 labels/page; each 60 x 42 mm, QR 28 mm, asset ID below. Vector QR in PDF, automatic pagination.
- lib/features/chargers/presentation/qr_label_selection_screen.dart: select many chargers, bulk select search results and retain selections across searches.
- lib/features/chargers/presentation/qr_label_preview_screen.dart: PDF preview, local PDF export and native Android printing.
- lib/features/chargers/presentation/charger_list_screen.dart: toolbar printer button enters batch label screen.
- lib/app/app.dart: /chargers/labels route, registered before /chargers/:id.
- test/qr_label_document_test.dart: pagination (1/18/19/37), payload, PDF header and invalid selection smoke tests.
- docs/m1.6-qr-labels.md: dimensions, printing and acceptance checklist.

## Dependency flow

ChargerRepository.list() -> selected immutable ID and assetCode list -> QrLabelDocument.generate() -> PDF bytes -> PdfPreview / Printing.layoutPdf / FlutterFileDialog.saveFile.
PDF QR data is identical to on-screen charger detail QR and scanner: dcms:charger:<uuid>.
New packages: pdf ^3.12.0 and printing ^5.14.3; existing flutter_file_dialog reused.
No cloud backend or new SQLite tables.

## Constraints

- A4 at 100% actual size; printer should support at least 10 mm left/right and 11 mm top/bottom margins. Physical print/scan QA required.
- Device must have a print service and printer for direct printing. PDF can be exported for PC printing.
- PDFs may expose asset UUIDs; .gitignore excludes DCMS-Label-QR-A4-*.pdf. Never commit real workshop/customer records.
- No local Flutter SDK in assistant's environment: analyzer, tests, PDF raster/print and Android build are unverified.
- Device-to-device QR lookup requires matching local charger record; there is no sync.
- Company approval is still required before handling actual company/customer data.

## Remaining M1

Excel import with preview/dedup; operator roles/audit attribution; verify backup/restore; native Android backup policy, printing/scanning and migration tests.

## M1.6 build fix

- Commit `aa8aee3`: added missing final class-closing `}` in `lib/features/chargers/presentation/qr_label_selection_screen.dart` after an Android build reported an unmatched `{` at the `_QrLabelSelectionScreenState` declaration.
- No data model or routing changes. Flutter analyzer and physical Android build still require user-side verification.

## Change policy

Update this map when modules, schema, integration interfaces or dependencies change.
