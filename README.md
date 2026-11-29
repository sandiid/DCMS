# DCMS — Data Charger Management System

Local-first Flutter Android application for tracking forklift battery chargers in a workshop.

## Development status
**Milestone 1.8 source committed; operators and audit history need Android migration testing.** Not approved for real company data.

## Implemented source
- Dashboard and searchable charger inventory
- Register and edit charger records; permanent UUID and sequential internal asset codes
- Owner/location catalogs with create/reuse, selection on registration/edit, search and readable detail display
- Charger detail view and on-screen QR generated from UUID
- Offline QR scanner with local SQLite lookup
- Camera/gallery photo attachments copied into app-private documents storage
- SQLite schema v4 with photo metadata, immutable asset identifiers, local operator profiles and audit events
- Local ZIP backup/restore containing all SQLite records and photo files, checksum validation and explicit restore confirmation
- Bulk QR label selection, 18 QR labels per A4 page, PDF preview, local PDF export and Android printer dialog
- XLSX charger import with worksheet and column mapping, row-by-row preview, duplicate detection and atomic SQLite commit
- Local operator selection (Technician/Supervisor/Admin as **metadata only**) and attributed charger audit trail

## Planned next
- Physical print/scan tests and PDF layout verification
- XLSX import Android acceptance and data-quality tests
- End-to-end backup/restore regression and interruption tests
- Authenticated role enforcement, app hardening, tests and Android builds

## Stack
Flutter/Dart, Riverpod, go_router, SQLite, image_picker, qr_flutter, mobile_scanner, archive, flutter_file_dialog, crypto, pdf, printing and excel_community (Dart >= 3.6). No Supabase connection is active.

## Safety for public GitHub repository
Do not commit company/customer records, workshop spreadsheets, real charger photos, credentials, local databases, or backups. Only synthetic fixtures belong here. Exported ZIP archives are **unencrypted**, so store them securely. Operator selection is **not** authentication or a security boundary. Private Android app files may be included in system backup unless OS/manifest policies are explicitly configured; this must be addressed before any company-data pilot.

## Docs
- [Setup](docs/setup.md)
- [Approved blueprint](docs/blueprint.md)
- [M1.3 test plan](docs/m1.3-test-plan.md)
- [M1.4 test plan](docs/m1.4-test-plan.md)
- [M1.5 backup and restore](docs/m1.5-backup-restore.md)
- [M1.6 A4 bulk QR labels](docs/m1.6-qr-labels.md)
- [M1.7 Excel import](docs/m1.7-excel-import.md)
- [M1.8 operators and audit](docs/m1.8-operators-audit.md)
- [Project map](project-map.md)
