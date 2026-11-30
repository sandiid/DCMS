# DCMS — Data Charger Management System

Flutter Android inventory system for industrial forklift battery chargers.

## Status — M3.2 Login-first UI + Supabase Workshop Operations

**New operational source: Supabase PostgreSQL** when the application is built with the approved DCMS publishable key. DCMS Workshop and DCMS Pilot are separate organizations.

**Important: cutover source is implemented but production migration from the existing HP has NOT been completed or Android-verified.** SQLite v4 and its old photos remain untouched until an administrator explicitly backs them up and migrates them. **No automatic offline sync** is available in the cloud version.

### What uses Supabase

- Supabase Auth email/password, organization membership and role enforcement.
- Workshop inventory count, list/search, charger create and edit, detail and QR lookup.
- Server-generated atomic sequential `CHG-xxxx` codes and permanent UUID QR payload `dcms:charger:<uuid>`.
- Optimistic version checking, operation-ID retry protection and authenticated audit events.
- Owner/location catalogs and cloud charger photos in private Supabase Storage.
- Excel XLSX batch import committed transactionally through server-side authorization.
- A4 multi-select QR label PDF/printing, scanning and detail pages read cloud assets.
- Admin-only operator management through `manage-operators` Edge Function.
- Explicit SQLite migration wizard: protected ZIP backup, snapshot import, photo/checksum upload and count verification.

### What remains local and why

- Original SQLite v4 database, operator metadata and private device photos remain **preserved**, accessible via `Dashboard → Arsip SQLite Lama` and `Backup & Restore`.
- Local ZIP backup/restore **only** affects the old SQLite archive; it does **not** back up or restore Supabase.
- Builds without a valid cloud configuration remain in labeled **legacy SQLite mode**. A configured cloud failure never silently falls back to SQLite writes.
- Online-only operational workflow: if offline, cloud writes do **not** proceed. Reliable offline outbox/synchronization is a future milestone.

## M3.6 — Operator Names in Charger Audit History

**Charger Detail → Riwayat Aktivitas** now displays the actual operator **`profiles.display_name`** instead of truncated Cloud Auth IDs. The dedicated deployed `workshop-audit` Edge Function checks the caller's confirmed Supabase session, active DCMS Workshop membership and charger scope before resolving names from existing audit actors. Historical SQLite operator names are unchanged. Missing profile names display an explicit placeholder instead of a misleading ID.

[Named audit backend, privacy rules and Android QA](docs/m3.6-audit-operator-name.md).

## M3.5 — Charger Condition (4 states)

Each Charger now displays a **read-only operational condition**: **Belum di test**, **Normal siap pakai**, **Normal tapi kurang part**, or **Rusak/butuh repair**. The app derives this from the existing Supabase PASS/FAIL inspection, active repair, shortage and Supervisor/Admin readiness workflows; PASS alone never grants "ready for use".

The **Charger** list has a **Kondisi Charger** dropdown (combinable with Volt/Ampere and text search), details show a condition card, and the XLSX/A4 report includes the condition column and filter scope. New chargers start as **Belum di test**. Until released by a supervisor, a PASS awaiting review stays in this conservative category; see the detail explanation.

[Condition rules, status precedence and Android acceptance](docs/m3.5-charger-conditions.md).

## M3.4 — Volt / Ampere Filter

The **Charger → Data Charger** page now has precise numeric **Volt (V)** and **Ampere (A)** filters that work independently or together (AND), alongside existing text search. Decimal comma and dot inputs are accepted, and an explicit Reset Filter clears them. The charger cards display V/A ratings.

Both XLSX Export and A4 Printing can use **Hasil Filter** to include only matching chargers, or **Semua Charger** for a full report. No new cloud write operations or database migrations.

[Electrical filter behavior and Android QA](docs/m3.4-charger-electrical-filters.md).

## M3.3 — Charger Report (Excel and Print)

From **Charger → Data Charger**, operators can export a read-only **Excel (.xlsx)** report or open Android **Cetak Laporan A4** with a print-ready PDF. Both actions reload current inventory via the appropriate data repository, honoring Supabase Auth/RLS and an optional search filter. XLSX includes asset codes, technical specs, owner, location, notes and update date; the A4 report uses a more compact 8-column layout.

[Export/print workflow, privacy notes and Android QA](docs/m3.3-charger-report-export.md).

## M3.2 — Login-first professional app UI

The app now starts on **Supabase Login** when no session exists. After successful login or when a saved session is still active, users land on the Workshop Dashboard. All authorized screens share persistent bottom tabs: **Dashboard, Charger, Scan, Spare Part, Akun**.

- Professional dark industrial theme and consistent Material 3 buttons/cards.
- Live dashboard metrics from the authenticated `DCMS Workshop`: total chargers, open part-shortage cases, quantity of needed spare parts, count of charger brands, and per-brand bars. No demo counts.
- Searchable charger cards, QR scan, import XLSX, PDF label tools and charger registration.
- Account screen includes current verified organization role, cloud administration, migration/archive and sign-out.
- Realtime route protection on Supabase Auth events: logout returns to Login, and cross-account cached data are invalidated.
- A build without valid Supabase configuration displays a setup error instead of entering unrestricted legacy mode.

[Login/navigation structure and Android QA guide](docs/m3.2-login-navigation-ui.md).

## M3.1 — Workshop Operations

In addition to M2.4 inventory, the app includes:

- **Charger inspections:** PASS/FAIL/incomplete with battery compatibility confirmation, SOP, test duration, voltage/current results and verified actor.
- **Readiness review:** Supervisor/Admin decides `ready_for_use` separately from PASS; open repairs/shortages and outdated post-repair inspection block readiness.
- **Repair workflow:** open, diagnose, in progress, waiting for parts, completed/cancelled, with priority and audit events.
- **Parts and shortages:** component catalog with part numbers/specifications/ownership; shortage reporting and resolution.
- **Stock and component transfers:** on-hand stock per location; Supervisor/Admin authorizes transfers and confirms compatibility; PostgreSQL prevents negative stock even with concurrent requests.
- **Procurement:** request, approve, order, receive and cancel; receiving increases stock once and records real Auth actor.
- **Durable workflow outbox:** workshop workflow commands are saved in an isolated local `dcms_workflow_outbox.db` *before* transmission. If connection breaks after server commit, manual retry uses the same operation UUID and cannot duplicate stock changes.

New entry points: **Dashboard → Komponen, Stok & Pengadaan**, **Dashboard → Periksa Antrean Operasi Cloud**, and **Charger Detail → Inspeksi, Kesiapan & Perbaikan**.

**Scope:** M3 workflow outbox supports manual replay but is not yet a full offline-first application. Existing charger CRUD, photos and Excel are online-only in cloud mode. Cloud backups and Android/multi-device verification remain mandatory before production.

[Module details, permissions and Android acceptance tests](docs/m3-workshop-workflows.md).

## Quick start — Windows / Android

```powershell
cd D:\MyProject\DCMS
git pull origin main
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run --dart-define-from-file=dcms.local.json
```

Create `dcms.local.json` by copying [cloud-config.example.json](cloud-config.example.json). Use the **publishable key** from the DCMS Supabase project, never a service-role or `sb_secret_` key. The local file is ignored by Git.

### Migrating the existing phone safely

1. Login with a verified **Admin** account in `DCMS Workshop`.
2. Use the **authoritative phone** containing the actual legacy records/photos.
3. Open `Dashboard → Migrasikan Database Lokal Lama`.
4. **Export a local ZIP backup first.** It is unencrypted; store it securely.
5. Confirm migration and allow owners, locations, chargers, audit events and private photo files to upload.
6. Verify record counts, sample photos and original printed QR labels in Supabase.
7. Keep the original SQLite database and backup during acceptance. Do **not** uninstall or clear app data.

**Migration is deliberately rejected** if the Workshop cloud database already contains records or if the snapshot conflicts with a previous incomplete migration. This wizard is **not** a merge tool for several independently modified Android devices.

Full instructions and acceptance test: [M2.4 Supabase Cutover](docs/m2.4-supabase-cutover.md).

## Technology

Flutter/Dart (SDK >=3.6), Riverpod, GoRouter, Supabase Flutter (v2), Supabase Auth, PostgreSQL with RLS, Edge Functions, private Supabase Storage, QR scanner, image picker, PDF/printing, Excel import and legacy SQLite backup/restore.

## Security and project boundaries

- Supabase project ref: `liokietykricwhdgohsd`, Singapore region; RLS limits reads to active organization members.
- Direct client writes to business tables are denied. Auth-validated Edge Functions invoke service-only, invoker-security PostgreSQL RPCs.
- The app contains only the public/publishable key. Never commit privileged keys, real company/customer records, device photos, spreadsheets, backup ZIPs or local database files to GitHub.
- Operator roles on SQLite are **legacy metadata**, not Supabase authorization.
- Custom SMTP and six-digit invitation email template must be configured before inviting employees.
- Supabase Security Advisor previously warned that leaked-password protection is disabled; configure [Auth password security](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection).
- Production needs a separate PostgreSQL/Storage backup and restore policy. A local ZIP backup is not sufficient.

## Key documentation

- [Android setup](docs/setup.md)
- [M2.4 Supabase cutover & verification](docs/m2.4-supabase-cutover.md)
- [M2.3 pilot implementation](docs/m2.3-online-pilot-implementation.md)
- [M2.2 operator management & SMTP](docs/m2.2-operator-management.md)
- [Supabase architecture & migrations](docs/supabase-foundation.md)
- [M1.5 legacy SQLite ZIP backup/restore](docs/m1.5-backup-restore.md)
- [Project dependency map](project-map.md)
