# DCMS Project Map — M3.6 Named Cloud Audit Actors (2026-11-30)

## M3.6 — Charger audit actor names instead of UUID prefixes

- **Problem:** `lib/features/chargers/data/charger_audit_repository.dart` previously rendered `actor_user_id.substring(0,8)` as `Operator Cloud 1e136d88`; profile display names were not resolved, while `profiles` RLS allows only self-read.
- **New backend:** `supabase/functions/workshop-audit/index.ts` is a strictly read-only Supabase Edge Function, deployed as `workshop-audit` v1 (ACTIVE, `verify_jwt=true`) to DCMS project `liokietykricwhdgohsd`. Validates caller Auth JWT & confirmed email, current active membership in **DCMS Workshop**, and target charger in the same org before using server-side credentials to read up to 200 audit events and only their associated `profiles.display_name`. Response contains event type, timestamp, details and resolved operator name, not email, role or user ID. No profile RLS expansion or direct Flutter service key.
- **Flutter:** `ChargerAuditRepository.forCharger` invokes the secured function, parses `operator_name` and preserves old timestamp/event labels. When a cloud profile is missing, backend explicitly labels `Nama operator belum diatur`; no invented or truncated ID-as-name. Legacy SQLite audit retains `local_operators.display_name`. Detail screen UI itself was already compatible with the resolved `operatorName`.
- **QA:** `test/charger_audit_operator_name_test.dart` covers valid actor name, missing name, invalid server records and title preservation. `docs/m3.6-audit-operator-name.md` records security, deployment and Android test steps. Backend function status and database profile/event schema/RLS verified; end-to-end signed-in Android result pending (no Flutter SDK).
- **Unchanged:** No schema, RLS, JWT claims, workflow permissions, charger/QR identities, audit actor IDs, original event records or private business data in Git.

# DCMS Project Map — M3.5 Four Charger Conditions (2026-11-30)

## M3.5 — Workflow-derived status of every charger

- **Four exact labels:** `untested` = Belum di test; `ready` = Normal siap pakai; `missing_parts` = Normal tapi kurang part; `needs_repair` = Rusak/butuh repair. Every successfully loaded charger resolves to exactly one.
- **Invariant:** condition is a **read-only projection**, not a manually editable `chargers.condition` field. `Normal siap pakai` requires last PASS after latest completed repair, no active repairs/shortages and a valid Supervisor/Admin readiness `ready_for_use` from existing server workflow. Any open repair or latest FAIL => needs repair; current PASS + active shortage => normal but missing parts; remaining/unreviewed => conservative Belum di test (details explain this bucket includes awaiting approval).
- **Evidence access:** `lib/features/chargers/data/charger_condition_repository.dart` fetches paginated tenant-scoped, RLS-controlled `charger_inspections`, `charger_readiness`, `charger_repairs`, `component_shortages`, grouped per authorized charger ID. Cloud read failure surfaces as error; no false 'untested' or 'ready' fallback. Legacy SQLite v4 without M3 workflow returns 'untested'.
- **Pure condition logic:** `lib/features/chargers/domain/charger_condition.dart`: enum, deterministic latest-inspection ordering, repair/shortage/readiness precedence, filter.
- **UI integration:** `charger_list_screen.dart` condition labels + condition dropdown combined with free-text/Volt/Ampere filters. `charger_detail_screen.dart` shows condition, explanation and refresh-error fallback. `charger_create_screen.dart` explains workflow-owned status. AutoDispose providers reload status on return from workflow. `app.dart` invalidates condition filter/providers on auth transitions.
- **Report integration:** `charger_report_document.dart` adds column M 'Kondisi Charger' to XLSX and a ninth printable PDF column. Filtering and all-vs-results report dialogue includes condition; report reads fresh workflow evidence and handles RLS failures, never writes data.
- **QA:** `test/charger_condition_test.dart` checks precedence, latest inspection, repair retest and approved ready; `test/charger_report_document_test.dart` checks column M. `docs/m3.5-charger-conditions.md` defines semantics, QA scenarios and operational limitations. Flutter/Android analysis, tests and Supabase end-to-end still pending (no Flutter SDK).
- **Unchanged:** no new dependencies, DDL/migration/RPC/Edge Function, asset UUID/QR, existing workflow authorization or stock mutation rules.

# DCMS Project Map — M3.4 Charger Volt/Ampere Filters (2026-11-29)

## M3.4 — Exact numeric specification filter + report alignment

- **UI:** `lib/features/chargers/presentation/charger_list_screen.dart` has independent numeric Volt and Ampere fields below search, combined AND matching, decimal comma/dot parsing, invalid-input hints and Reset Filter; charger cards now show rated V/A.
- **Single filter logic:** `lib/features/chargers/domain/charger_electrical_filter.dart` handles parsing, strict positive-number validation, exact equality for database `num` or numeric text, and filtered subsets. Missing/nonmatching electrical values are excluded when a criterion is active.
- **Provider flow:** `chargerFilteredListProvider` maps `AsyncValue` from existing `chargerListProvider`, so typing V/A filters already authorized/paginated charger list locally instead of repeatedly requesting Supabase. Existing free-text search continues at repository level, with ownership/location/etc.
- **Report integration:** both XLSX and A4 print paths fetch an authorized fresh list, then call the same `ChargerElectricalFilter.apply`. Users can export All Chargers or Results of Search + Electrical Filters, with criteria recorded in report metadata.
- **Account separation:** `lib/app/app.dart` invalidates new `chargerElectricalFilterProvider` alongside search/inventory providers on Supabase Auth changes.
- **Test coverage:** `test/charger_electrical_filter_test.dart` covers Volt only, Ampere only, combined criteria, decimal comma, null values, invalid values and reset; `test/charger_electrical_filter_widget_test.dart` exercises field entry/count/reset. Android acceptance in `docs/m3.4-charger-electrical-filters.md`.
- **Unchanged:** Supabase RLS and tables, UUID/QR, workshop stock, source data, XLSX/PDF formats, server functions and migration schemas. No new dependencies.
- **Verification pending:** Flutter/Dart SDK not available in assistant environment; run `flutter analyze`, `flutter test` and Android device QA before production use.

# DCMS Project Map — M3.3 Charger Report Export (2026-11-29)

## M3.3 — Excel XLSX and print-ready A4 inventory report

- **Read-only data flow:** `ChargerListScreen` → `chargerRepositoryProvider.list(query:...)` → organization-scoped Supabase Workshop rows (paginated and RLS-checked), or explicit legacy SQLite rows. Never uses only currently rendered cards and never runs write commands.
- **Generator:** `lib/features/chargers/domain/charger_report_document.dart` produces real XLSX (`excel_community`, already installed) and A4 landscape PDF (`pdf`, already installed). The XLSX has 12 operational columns, metadata, typed numeric cells and strings written as text instead of formulas. The PDF has 8 print-friendly columns, repeated page headers and page numbers.
- **UI:** `lib/features/chargers/presentation/charger_list_screen.dart` exposes **Export Excel** (`flutter_file_dialog` Android save picker) and **Cetak Laporan A4** (`printing` system print dialog). With a non-empty search, users choose all chargers or the current search result. Read and generation progress is visible; errors and cancelled save are reported.
- **Guardrails:** 5,000-row export memory limit; scoped auth/RLS; no privileged key, no database changes, no company-data export to GitHub/cloud by this feature. Locally saved XLSX/PDF and print spools should be protected by company policy. Excel export is not a PostgreSQL/Storage backup.
- **QA:** `test/charger_report_document_test.dart` checks XLSX layout/data, numeric types, formula-like string preservation and PDF signature. `docs/m3.3-charger-report-export.md` describes Android acceptance. Flutter SDK unavailable in assistant runtime: analyze/tests/Android printer not yet verified.
- **Dependencies:** no new pubspec packages, SQL migrations, RLS rules, server functions or QR changes.

# DCMS Project Map — M3.2.1 Workflow Async Refresh Hotfix (2026-11-29)

## M3.2.1 — Fix Flutter setState Future-return crash

- **Root cause:** expression-bodied `setState(() => overview = load())`, `setState(() => overview = repo.chargerOverview(...))`, and `setState(() => pending = repository.pendingOperations())` returned `Future` to Flutter and triggered the runtime red screen.
- **Changed source:** `lib/features/workflows/presentation/workshop_parts_screen.dart`, `charger_workflow_screen.dart`, and `pending_workflows_screen.dart`.
- **Lifecycle:** load the initial `Future` directly in `initState()` without `setState`; on manual refresh/success/replay, create the `Future` outside a synchronous `setState(() { ... })` and guard with `mounted`.
- **Unchanged:** Supabase reads/writes, outbox operation IDs, RLS policies, migrations, stock accounting, charger QR data and navigation.
- **Verification pending:** Flutter SDK unavailable in assistant environment. Run `flutter analyze`, `flutter test`, and Android smoke-test all three workflow tabs including reload, failed network and retry. No release build validated yet.

# DCMS Project Map — M3.2 Login-first Navigation & Dashboard + M3.1 Workflows (2026-11-29)

## M3.2 — Login first, persistent navigation and professional dashboard

- **Entry/Auth routing:** `lib/app/app.dart` now listens to Supabase Auth events and uses `dcmsRouteRedirect` in `lib/app/navigation_rules.dart`. No session → `/login`; existing session → `/`; missing/failed cloud config → `/setup`. Guest OTP invite activation `/cloud/activate` remains available. In the configured application there is **no silent SQLite fallback** for a guest.
- **Persistent shell:** `lib/app/dcms_navigation_shell.dart` renders five fixed destinations (Dashboard, Charger, Scan, Spare Part, Akun) across authorized app screens. Nested charger routes select Charger, cloud/operator/migration routes select Akun. The core router uses one `ShellRoute` rather than duplicating bottom navigation.
- **UI theme:** `lib/app/dcms_theme.dart` defines deep navy surfaces, electric-blue primary actions, teal/amber status and consistent Material 3 cards/buttons/inputs.
- **Login:** `lib/features/auth/presentation/dcms_login_screen.dart` uses existing Supabase Auth email/password, invitation activation link and user-visible error handling. No public self-sign-up added.
- **Account:** `lib/features/auth/presentation/dcms_account_screen.dart` resolves active workshop role from protected organization membership (not user metadata); links to Cloud operator admin, pending operations, legacy migration and backup; confirms logout.
- **Dashboard:** `lib/features/dashboard/presentation/dashboard_screen.dart` renders Supabase Workshop charger count, active shortage count, summed required parts, distinct charger brands and proportional brand bars. It uses paginated RLS-scoped data with no hardcoded screenshot/test metrics. Quick actions open Scanner, inventory, new charger, Spare Parts and pending operations. Existing `chargerCountProvider` retained for create/import/migration invalidations.
- **Charger inventory:** `lib/features/chargers/presentation/charger_list_screen.dart` upgraded with search, accessible cards, PDF label/Excel/scan controls and empty/error/retry states, reusing the same cloud-aware repository.
- **Cache isolation:** Auth changes invalidate Riverpod charger count, search result, details, photos and audit providers to avoid stale cross-user screens; database RLS is still authoritative.
- **Tests:** `test/navigation_dashboard_test.dart` checks unauthenticated redirects, OTP exception, nested tab mapping and KPI calculations.
- **Documentation/QA:** `docs/m3.2-login-navigation-ui.md` includes full flow and Android acceptance checklist. This is a UI/navigation-only release, not a change to PostgreSQL, asset UUID or QR payloads.

## M3.1 — Full operational modules + resumable workflow writes

The newer M3 modules extend the inventory blueprint. Historical M1–M2 sections remain below for traceability, but the *current source* is M3.1.

| Layer | Source | Dependency / effect |
|---|---|---|
| Database structure | `supabase/sql-reference/m3_workflow_schema.sql` | RLS-protected `charger_inspections`, `charger_readiness`, `charger_repairs`, `components`, `component_stock`, `component_shortages`, `component_transfers`, `purchase_requests`, and private `dcms_workflow_operations` |
| Transactional server workflow | `supabase/sql-reference/m3_workflow_rpc.sql` | `dcms_workflow_command` with active member role checks, immutable UUID operation IDs, atomic stock changes, audited inspection/repair events and separate PASS vs ready decision |
| Backend gateway | `supabase/functions/workshop-workflows/index.ts` | Verifies Supabase Auth user JWT and confirmed email before calling service-role-only RPC. Never trusts role/actor IDs supplied by Flutter |
| SQL performance | `supabase/sql-reference/m3_workflow_fk_indexes.sql` | FK coverage for readiness reviewer and purchase shortage relationships |
| Workflow data access | `lib/features/workflows/data/workshop_workflow_repository.dart` | Tenant-scoped read models and HTTP commands. Every command staged to private SQLite outbox BEFORE network transmission |
| Durable pending queue | `lib/features/workflows/data/workflow_outbox.dart` | Separate `dcms_workflow_outbox.db`, keyed by authenticated actor, preserves idempotent commands across Android restarts and temporary disconnection; does not change legacy `dcms.db` |
| Charger testing and repair UI | `lib/features/workflows/presentation/charger_workflow_screen.dart` | Inspector logs SOP/compatibility/PASS, Supervisor/Admin reviews ready-for-use, repair lifecycle and shortage reports |
| Component/stock/procurement UI | `lib/features/workflows/presentation/workshop_parts_screen.dart` | Component catalog, location stock, approved transfers and procurement lifecycle |
| Queue recovery UI | `lib/features/workflows/presentation/pending_workflows_screen.dart` | Per-user pending operation replay and explicit cancellation warning |
| Navigation | `lib/app/app.dart`, `dashboard_screen.dart`, `charger_detail_screen.dart` | Routes `/workshop/parts`, `/workshop/pending`, `/chargers/:id/workflow` |
| Tests | `test/workflow_operation_test.dart` | Stable immutable operation ID and JSON payload persistence/replay behavior |
| Documentation | `docs/m3-workshop-workflows.md` | Complete feature matrix, authorization boundaries, QA checklist and remaining limitations |

**Business safety:** A PASS inspection is not equal to READY. A separate Supervisor/Admin authorization, a current PASS after the latest completed repair, and no active repair/shortage are necessary for READY. Concurrent readiness-sensitive actions lock the charger row to prevent wrong status. An authorized stock transfer debits and credits stock in one PostgreSQL transaction; procurement reception is idempotent.

**Scope warning:** The outbox is currently **M3 workflow-only** and is manually retried. M2.4 charger CRUD, photos and Excel imports are still online-only. No complete two-way offline sync or offsite automated Postgres + Storage backup has been delivered. Old SQLite v4 asset data must still be migrated via M2.4 wizard on the authoritative Android phone after ZIP backup and verification. Do not claim full production readiness until Android and cross-device QA succeeds.

## Current operational architecture

**Configured builds:** Flutter UI → Riverpod → cloud-aware repositories → Supabase Auth → organization-scoped RLS SELECT or JWT-verified Edge Function (`workshop-assets`) → service-role-only PostgreSQL RPC → PostgreSQL + private Storage. Main operational tenant is `DCMS Workshop`. `DCMS Pilot` is isolated.

**Cloud configuration absent:** explicit legacy SQLite v4 mode remains available for recovery. **Cloud startup failure with valid build config never permits silent SQLite writes.** No offline-first cloud sync engine yet.

**Data integrity:** Legacy SQLite photos and rows have not been remotely erased; the migration wizard requires user-generated local ZIP backup and administrator confirmation. Initial production migration/on-device acceptance is still pending. The Supabase Workshop currently remains empty pending the user's authoritative-device migration.

### M2.4 module map and dependencies

| Module | Entry point / dependency | Current behavior |
|---|---|---|
| Supabase initialization | `lib/core/cloud/cloud_runtime.dart`, `main.dart` | Build URL/key validation; `shouldUseCloud` blocks accidental local fallback |
| Cloud organization + Data API | `lib/features/cloud/data/cloud_workshop_repository.dart` | Resolve active Workshop membership, read charger/owner/location via RLS, invoke Edge commands |
| Charger repository | `lib/features/chargers/data/charger_repository.dart` | Cloud count/list/detail/create/edit if cloud-configured, legacy SQLite otherwise; UUID/QR code preserved |
| Owner/location catalogs | `lib/features/chargers/data/asset_catalog_repository.dart` | Cloud catalog reads and server-checked create, legacy SQLite fallback |
| Photo storage | `lib/features/chargers/data/charger_photo_repository.dart` | Private Supabase Storage upload/download + server metadata/audit, temp cache for UI; legacy local photo files retained |
| Audit history | `lib/features/chargers/data/charger_audit_repository.dart` | Read organization-scoped cloud events with server Actor UUID/legacy names; legacy local audit fallback |
| XLSX import | `lib/features/import/data/charger_import_repository.dart`, `charger_import_screen.dart` | Cloud transactional import with stable operation UUID and server dedup/permissions; legacy SQLite fallback |
| QR, PDF, detail, dashboard | `lib/features/chargers/presentation/*`, `dashboard_screen.dart` | Reuse cloud-aware repository; no QR identifier changes; cloud online-only |
| Verified Auth + operator admin | `lib/features/cloud/presentation/cloud_screen.dart`, `cloud_operators_screen.dart`, `manage-operators` | Supabase Auth, active membership and server-enforced roles |
| Legacy archive and migration | `legacy_inventory_screen.dart`, `legacy_migration_screen.dart`, `legacy_migration_service.dart` | Read-only SQLite archive, local ZIP backup, one-time SQL/Storage import, photo SHA-256 & count verification |
| Legacy backups | `lib/features/backup/data/dcms_backup_service.dart` | **SQLite v4 only**; not a backup of cloud PostgreSQL/Auth/Storage |

### Remote cloud SQL and deployed functions

- Edge Function `workshop-assets` (`verify_jwt=true`): `supabase/functions/workshop-assets/index.ts` supports create, version-checked update, catalogs, photo metadata, Excel import, legacy snapshot and photo reconciliation. Validates `auth.getUser(jwt)` before server-owned credentials are used.
- `dcms_workshop_command`: service-role-only `SECURITY INVOKER` RPC for workshop mutations, atomic `CHG-xxxx`, idempotent creation with `charger_create_operations`, optimistic `row_version`, actor-attributed audit and role gating.
- `dcms_workshop_import_xlsx`: service-role-only idempotent full-batch transaction; `charger_import_operations` ledger.
- `dcms_attach_charger_photo`: verify private Storage object against charger and audit upload.
- `dcms_import_legacy_snapshot`, `dcms_finalize_legacy_photo`, `dcms_complete_legacy_migration`: Admin-only trusted cutover preserving local UUID, asset code, owner, location, event and photo IDs; cloud migration status tracked by `dcms_legacy_migrations`.
- While `dcms_legacy_migrations.status=pending_photos`, workshop writes are blocked until photo reconciliation completes.
- Security: RLS enabled for public tables, private Storage with org + charger folder checks, client write grants revoked, no service key in Flutter. Cloud writes have **not** been verified end to end on Android.
- SQL reference snapshot: `supabase/sql-reference/m2_4_workshop_cloud_functions.sql` (functions/grants reference; remotely applied migration history is canonical).
- Migration versions and on-device acceptance checklist: `docs/m2.4-supabase-cutover.md`.

### Remaining M2.4 verification and future work

1. **Do not delete SQLite or uninstall the Android app before migration and ZIP backup verification.**
2. Run latest Flutter analyzer/test; perform authenticated Android Workshop CRUD, private photo upload, Excel import, QR and PDF tests.
3. Run a protected one-time migration from the authoritative original HP; verify every record count and multiple printed UUID QR labels.
4. Add proper cloud PostgreSQL/Storage backup and tested restoration, custom SMTP and leaked-password protection.
5. Future: SQLite outbox, offline retry/sync, conflict resolution and multi-device offline testing (not present in M2.4).

## Historical M1.8 and M2.1–M2.3 sections below

The sections below record the state **at earlier milestones**. Statements that charger CRUD was local-only or that cloud writes did not exist were true then but are superseded by M2.4 above.

## Application
- `lib/main.dart`: Flutter Riverpod bootstrap.
- `lib/app/app.dart`: `go_router` routes for dashboard, charger inventory/new/detail/edit, QR scan, bulk label print, XLSX import, backup and **/operators**.
- `lib/features/dashboard/presentation/dashboard_screen.dart`: local charger count, backup entry and active operator selector.

## Database
- `lib/core/database/local_database.dart`: **SQLite v4**. Existing tables `chargers`, `owners`, `locations`, `charger_events`, `charger_photos`, `asset_counters`; new `local_operators` and charger event-history index. Upgrade v3→v4 preserves previous records.
- Charger IDs/UUID and QR payloads remain immutable; no cloud synchronization.

## Charger management and QR
- `lib/features/chargers/data/charger_repository.dart`: list/search/count, create/edit/get, owner/location changes, audit events with selected operator.
- `lib/features/chargers/data/asset_catalog_repository.dart`: owner and location selections/creation; new catalog entries require a selected operator, though global catalog-creation audit events are not yet implemented.
- `lib/features/chargers/data/charger_photo_repository.dart`: app-private file persistence, photo metadata and operator-attributed photo audit.
- `lib/features/chargers/data/charger_audit_repository.dart`: latest 200 charger events, joined with local operator names.
- `lib/features/chargers/presentation/charger_create_screen.dart`: register/edit with owner/location; refresh audit on edit.
- `lib/features/chargers/presentation/charger_detail_screen.dart`: specs, QR, photos, **Riwayat Aktivitas**.
- `lib/features/chargers/presentation/charger_list_screen.dart`: search, scan, XLSX import, bulk PDF printing.
- `lib/features/chargers/presentation/charger_scan_screen.dart`: local `dcms:charger:<uuid>` lookup.
- `lib/features/chargers/domain/qr_label_document.dart`, `qr_label_selection_screen.dart`, `qr_label_preview_screen.dart`: A4 18 labels per page, multi-select, export PDF and Android printing.

## XLSX import
- `lib/features/import/data/xlsx_import_parser.dart`: bounded Excel sheets.
- `lib/features/import/domain/charger_import_review.dart`: mapping/validation/duplicate preview.
- `lib/features/import/data/charger_import_repository.dart`: atomic SQL batch, attributed `excel_imported` events.
- `lib/features/import/presentation/charger_import_screen.dart`: file picker, sheet selection, column mapping, reviewed import confirmation.

## M1.8 operators and audit
- `lib/features/operators/data/operator_repository.dart`: local operator profiles, roles technician/supervisor/admin (metadata), session-only active operator selection and `requireId()` write guard.
- `lib/features/operators/presentation/operator_screen.dart`: create/select local operator. **No login/PIN or real role enforcement**.
- All charger mutations (create, edit, photo, XLSX) obtain active operator before writing. Historical events without an operator remain nullable and are displayed as unknown/legacy.
- `test/operator_session_test.dart`: validation of active/missing/inactive operator.
- `docs/m1.8-operators-audit.md`: behavioral, security, migration and device QA.

## Backup and restore
- `lib/features/backup/data/dcms_backup_service.dart`: local ZIP manifest, photo checksums, staged photo restore and transactional SQLite record restore.
- **Backup v2 / DB v4 includes `local_operators`**. Restore also accepts legacy backup v1 / DB v3 with an empty operator list. After restore, selected operator resets.
- `lib/features/backup/presentation/backup_screen.dart`: restore confirmation and operator count preview.
- ZIP files are plaintext and must be protected; existing app-private photo files may remain on disk after successful restore.

## Dependency / integration map
Flutter UI → Riverpod → repositories → SQLite v4.
ActiveOperatorIdProvider → OperatorSession.requireId → write repository → event.operator_id → audit repository → charger detail.
Image picker → app-private photos → SQLite metadata.
QR/scan → UUID → charger record.
XLSX parser → import review → transaction → charger/audit records.
Backup snapshot → ZIP manifest/photos → Android file dialog → restore to SQLite and app-private storage.

No changes to pubspec dependencies in M1.8; the project uses Dart SDK >=3.6, flutter_riverpod, go_router, sqflite, image_picker, qr_flutter, mobile_scanner, archive, crypto, pdf, printing and excel_community.

## Safety and limitations
- **Operator role labels are not authorization.** Any user can create/select any operator; impersonation is possible. Do not treat this as a secure audit trail or permission gate.
- SQLite and file storage are not jointly atomic; backup and restore must pass device interruption/recovery tests.
- Android system backup privacy settings and company permissions need approval before company data.
- Public GitHub must contain code, docs and synthetic tests only.
- Latest source not Android-build-verified in assistant runtime; rely on CI for analyzer/unit tests and test on the user's Android device.
- Locally assigned CHG codes are not safe to merge across independently edited devices.

## Remote Supabase cloud foundation (2026-11-29)

- Project `DCMS`, organization `Krelo`, project ref `liokietykricwhdgohsd`, Singapore `ap-southeast-1`. Quoted creation cost US$0/month.
- PostgreSQL tables: `organizations`, `profiles`, `organization_members`, `owners`, `locations`, `chargers`, `charger_events`, `charger_photos`, `asset_counters`.
- All nine public tables have RLS enabled; authenticated users have **read-only** access to their active organization's business rows. Asset counters deliberately private to clients. No unauthenticated business table privileges.
- Private `charger-photos` Supabase Storage bucket with active-member read-only policy and 10 MB object limit.
- Cloud schema supports existing UUIDs, `CHG-xxxx` codes, cross-org foreign key checks, `row_version`, and legacy operator attribution fields. **Bootstrap update (2026-11-29):** one email-verified Auth user has an `Admin DCMS` profile and active `admin` membership in the newly created `DCMS Workshop` organization; no chargers/owners/locations/photos have been migrated.
- Supabase migrations were applied and verified through connected Supabase tools; see `docs/supabase-foundation.md` for migration records, security and staged migration plan.
- **M2.1 adds a separate authenticated read-only Flutter cloud integration.** The existing `lib/core/database/local_database.dart` remains the only active application write database; no synchronization or cloud CRUD is implemented.
- Next dependencies: Supabase Auth operator mapping and admin bootstrap, secure write operations and asset code allocator, safe SQLite/photo migration, and offline sync conflict handling. Do not cut over or insert real business data until these are verified.

## M2.1 — Flutter Supabase Auth and read-only Cloud area

- `pubspec.yaml`: exact version `supabase_flutter: 2.15.4`, chosen for the existing Dart SDK floor. The v2 `anonKey` argument receives the modern `sb_publishable_...` key.
- `pubspec.lock`: committed from passing GitHub Actions package resolution for reproducible CI builds. Lock currently reflects the CI stable Flutter SDK; an older local SDK may re-resolve compatible transitive packages.
- `lib/core/cloud/cloud_runtime.dart`: optional Supabase initialization using compile-time `SUPABASE_URL` (restricted to the approved project) and `SUPABASE_PUBLISHABLE_KEY`; rejects secret/service keys and placeholder keys. Failure never prevents local application startup.
- `lib/main.dart`: invokes `CloudRuntime.initialize()` before the existing `ProviderScope`.
- `lib/features/cloud/data/cloud_catalog_repository.dart`: `CloudMembership` and `CloudCharger` read models; Supabase Auth/RLS-filtered SELECT of `organization_members` and `chargers`, limited to first 250 rows.
- `lib/features/cloud/presentation/cloud_screen.dart`: operator email/password login, session-aware refresh, sign out, authorized organization choice and read-only cloud charger preview. **No sign-up, write APIs, or privilege elevation.**
- `lib/app/app.dart`: `/cloud` route; Dashboard exposes `Supabase Cloud / Login` button.
- `cloud-config.example.json`: public template only; untracked `dcms.local.json` passed via `--dart-define-from-file` and ignored by `.gitignore`.
- `test/cloud_config_test.dart`: build key/project guard and cloud row mapping.
- `docs/m2.1-flutter-supabase-auth.md`: setup, admin bootstrap prerequisites, Android release Internet permission and acceptance tests.

Data separation: existing charger operations, PDFs/labels, photos, scanner and backup remain on SQLite v4. The cloud charger screen is **read-only**. Supabase holds one verified Admin membership and an empty charger catalog; no charger rows have been migrated.

Security boundary: the Supabase publishable key may be included in a mobile app; SQL privileges and organization-scoped RLS control reads. No service keys or elevated credentials are in the client. Local operator role metadata is not Supabase Auth identity. No live cloud writes/asset number allocation until server-side authorization and sync are built and tested.

## M2.2 — Admin Operator Management (2026-11-29)

- `supabase/functions/manage-operators/index.ts`: deployed JWT-verified Supabase Edge Function; service credentials only in server environment. Auth.getUser(jwt) validates actual caller, then server checks active `organization_members.role=admin` for each action and requested organization.
- API supports `list` (up to 100 members and Auth email), `invite` (new email via `auth.admin.inviteUserByEmail` or attach an already-existing Auth identity), `set_role` and `set_active`. Admin cannot modify own role/status through this route. New invitations are technician/supervisor only; admin elevation is an explicit later role change.
- Remote PostgreSQL migrations: `dcms_operator_membership_guard_and_audit`, `dcms_atomic_operator_membership_audit_trigger`, `dcms_explicit_operator_audit_client_deny`, `dcms_membership_updater_foreign_key_index`. Add `organization_members.updated_by` to record authenticated actor; an atomic audit trigger logs invitation/role/activation changes to private RLS-protected `operator_membership_audit`. A database guard prevents removal of the last active Admin; test succeeded.
- `lib/features/cloud/data/cloud_operator_admin_repository.dart`: client DTO + Edge Function invocation (no service key).
- `lib/features/cloud/presentation/cloud_operators_screen.dart`: Admin-only roster, invitation form, role and status change confirmations.
- `lib/features/cloud/presentation/cloud_invite_activation_screen.dart`: recipient enters email + invite OTP (`OtpType.invite`) + personal password; no deep links needed if Invite template contains `{{ .Token }}`.
- `lib/app/app.dart`: `/cloud/activate` and `/cloud/operators/:organizationId` routes.
- `lib/features/cloud/presentation/cloud_screen.dart`: Admin operator management entrypoint after selecting a membership; "Punya kode undangan operator?" entry before login.
- `test/cloud_operator_models_test.dart`: DTO mapping tests.
- `docs/m2.2-operator-management.md`: setup, limitations, server security and test matrix.
- SMTP WARNING: Supabase default SMTP only allows pre-authorized Supabase organization-team recipient addresses. Before real employee invitation, an approved custom SMTP and Invite user email template containing `{{ .Token }}` MUST be configured in Supabase Auth settings. This has not been configured or tested, and **no invitations were sent during development**.
- Cloud charger CRUD and SQLite offline sync remain untouched. Local operator selector is untrusted metadata and cannot grant cloud role.

## M2.3 — Charger Cloud Write & Migration Readiness (design only, 2026-11-29)

- `docs/m2.3-charger-cloud-migration-plan.md` maps SQLite v4 tables to cloud schema and defines server-verified role checks, immutable UUID + asset codes, transactional per-org asset sequencing, idempotent operations, optimistic version conflicts, secure photo flows, data integrity checks and offline outbox requirements.
- **Planning only:** No charger write permission or cloud sync has been enabled. Current Supabase `chargers` still contains 0 rows, and the existing Flutter SQLite repository remains the only charger write path.
- Critical migration gate: validate M1.5 local ZIP restoration and QR compatibility before importing operational data. Operator SMTP setup and on-device Auth test remain pending.

## M2.3 — Online-only Charger Pilot (2026-11-29)

- **Sandbox isolation:** created separate `DCMS Pilot` organization; same verified initial Admin is an active member. `DCMS Workshop` remains read-only and contains no migrated chargers.
- Supabase migration `20261129053426_dcms_pilot_create_charger_atomic_idempotent_rpc`:
- `supabase/sql-reference/m2_3_atomic_charger_pilot.sql`: recorded SQL definition retrieved from remote project for future migration reconstruction; do not reapply directly to live DCMS. added protected `charger_create_operations` ledger, service_role-only `public.dcms_register_charger_pilot` SECURITY INVOKER SQL RPC, server-side membership and sandbox checks, atomic per-org asset numbering, UUID creation, transactionally written `created` event and idempotent retries.
- `supabase/functions/pilot-create-charger/index.ts`: JWT-verified Edge Function; uses server-side Auth.getUser to obtain verified actor and calls service-only RPC. It does not expose service credentials.
- `lib/features/cloud/data/cloud_pilot_charger_repository.dart`: validated online-only dummy input and request/reply structs.
- `lib/features/cloud/presentation/cloud_pilot_charger_screen.dart`: dummy-only opt-in, fixed operation UUID/payload on retry, confirmation on abandonment, new created-asset result display.
- `lib/features/cloud/presentation/cloud_screen.dart`: link to pilot registration only when `DCMS Pilot` membership selected; `lib/app/app.dart` adds `/cloud/pilot/:organizationId/new`.
- `test/cloud_pilot_charger_test.dart`: input validation and output model tests; `docs/m2.3-online-pilot-implementation.md`: precise staged QA and rollback proof.
- SQL transaction tests passed (idempotent replay, two different codes, rejection of different-payload retry, nonmember/real workshop rejection, event count). Transaction rolled back; cloud still had zero charger rows at the point of testing.
- **Still no change** to existing `lib/features/chargers/data/charger_repository.dart`, local SQLite v4/QR, photo/backup/import systems. Cloud pilot cannot import old data or perform cloud updates; mobile end-to-end tests and multi-device concurrency still pending.

## Remaining work
Authenticated operator access and enforceable permissions; strong audit; import/print/restore acceptance testing; Android backup policy; real-device deployment decision.

## Change policy
Update this map whenever modules, database schema, dependencies, integration boundaries or behavior change.

## M3.6 — Rental customer condition

Adds `normal_rental_customer` as a fifth derived condition. Only approved ready chargers owned by the company at a `customer_site` qualify. Repair, shortage and inspection precedence is unchanged. The condition repository reads existing owner/location relations; no database migration. List, detail, filter and report use the shared enum. Returning to workshop restores ready when still eligible.
