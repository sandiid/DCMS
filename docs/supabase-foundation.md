# DCMS — Supabase Cloud Foundation (2026-11-29)

## Remote project
- Project name: **DCMS**
- Project ref: `liokietykricwhdgohsd`
- Organization: **Krelo** (`oqbfftqinpvyihtzlkdd`)
- Region: **Singapore / ap-southeast-1**
- Dashboard: https://supabase.com/dashboard/project/liokietykricwhdgohsd
- API URL: `https://liokietykricwhdgohsd.supabase.co`
- Organization plan when created: **Free**; confirmed project creation quote **US$0/month**. This is not a guarantee of unlimited free storage, network or long-term production uptime.
- Project creation and database migrations have been completed. No workshop data has been uploaded.

## Migrations applied on remote project
1. `20261129031503_dcms_initial_cloud_schema_rls_storage`: 9 tables, read-only membership-scoped RLS and private photo bucket.
2. `20261129031522_dcms_explicit_private_asset_counter_policy`: explicit client-deny read policy for internal counter.
3. `20261129031536_dcms_cover_foreign_key_indexes`: supporting indexes for actor, creator, owner and location foreign keys.

These migrations were applied directly through the Supabase management connector. **Do not recreate them manually on the same project**. Before local development/CI replication, pull the remote migration history/schema with the official Supabase CLI workflow and review the generated migrations. The GitHub repository currently does not contain a generated schema snapshot.

## Public tables

| Table | Purpose | Migrates SQLite v4? |
|---|---|---|
| `organizations` | Workshop / tenant root, UUID | New |
| `profiles` | User details linked to `auth.users` | New |
| `organization_members` | Verified user/workshop relationship and technician/supervisor/admin role | Replaces local operator selection; old operator IDs are not blindly converted to verified accounts |
| `owners` | Asset owners by organization | Yes, preserving UUID |
| `locations` | Asset locations by organization | Yes, preserving UUID |
| `chargers` | Asset registry, organization scope, UUID, immutable human ID, optional serial, owner/location | Yes, preserving UUID and `CHG-xxxx` |
| `charger_events` | Audit history, authenticated actor, legacy operator ID/name snapshot | Yes, preserving event UUID and history |
| `charger_photos` | File references, optional local legacy path, hash/size | Yes, preserving photo UUID |
| `asset_counters` | Per-workshop asset number state | Derived from highest migrated CHG serial |

`chargers.row_version` is introduced for future conflict detection, but **no sync engine, version bump enforcement or atomic code allocator is implemented yet**. Record changes from several devices must not be enabled until those constraints are enforced server-side.

Composite foreign keys enforce that owner, location, charger event and photo references cannot cross organization boundaries. A charger serial number is not a primary key and may be absent.

## Security status
- RLS is **enabled on every one of the nine public tables**.
- Authenticated members can SELECT records of their own active organization; users can SELECT only their own profile and membership row.
- Neither `anon` nor `authenticated` is granted direct INSERT/UPDATE/DELETE on business tables. All business data is intentionally **read-only from the client for now**.
- `asset_counters` is entirely private to clients; no SELECT grant or mutations, with an explicit deny-all RLS policy.
- **Bootstrap update (2026-11-29):** one email-verified Auth user was linked to a new `DCMS Workshop` organization with an active `admin` membership and `Admin DCMS` profile through trusted SQL. No charger, customer or photo records have been migrated. Auth password leaked-credential protection is disabled according to the latest Security Advisor; enable it where supported.
- **Do not use `auth.user_metadata` or client-selected role fields as proof of permissions.** Authorization comes from server-controlled `organization_members` combined with `auth.uid()`.
- Never put a Supabase `service_role` key or other secret in Android code, `.env.example`, or public GitHub. A publishable key can be used in the Flutter client after RLS is reviewed.
- Remote security advisors reported zero issues after initial setup. Performance advisor has only informational **unused indexes** notices because the tables are newly created and empty; foreign-key index warnings were addressed. Recheck advisors after any future migration and RLS or Storage policy change.
- No customer data or employee accounts have been created.

### Storage
- Private bucket: `charger-photos`
- Max object size: 10 MiB; MIME: JPEG, PNG, WebP, HEIC.
- Proposed path scheme: `<organization_uuid>/<charger_uuid>/<photo_uuid>.<ext>`.
- SELECT policy requires active membership in the organization named by the path prefix.
- **No client upload/overwrite/delete policies exist yet.** The photo upload workflow must be implemented with checked membership, charger ownership relationship and appropriate audit events. Do not make the bucket public as a workaround.

## SQLite → Postgres migration strategy

### Phase 1 — foundation (**complete**)
New remote Supabase project, schema, RLS and Storage bucket. Existing DCMS Flutter stays SQLite v4.

### Phase 2 — authenticated access (**not started**)
Set up Supabase Auth. Decide the initial admin's verified user ID, create workshop organization membership through a trusted admin process, and test RLS with admin, technician, unrelated user and unauthenticated sessions. Configure password recovery and account enrollment. Do not create employee profiles or assign admin privileges based solely on their names.

### Phase 3 — write operations and unique asset codes (**not started**)
Add server-side methods with explicit membership and role checks for charger create/edit, ownership/location changes, import and photo metadata. Allocate `CHG-xxxx` atomically per organization; enforce immutability of charger UUID/asset code and increment `row_version` on updates. Audit the real `auth.uid()`, not an arbitrary UI-supplied ID.

### Phase 4 — migrate existing data (**not started**)
1. First validate backup/restore of the original SQLite database **and photos** on a test device.
2. Export the SQLite v4 snapshot without erasing old records.
3. Establish the target organization and map owner/location UUIDs, charger UUID/asset codes, events and photo UUIDs. Resolve local operator names/IDs to verified Auth users **only with evidence**; otherwise preserve them as legacy attribution fields.
4. Import users/organizations/owners/locations/chargers/events/photo metadata in foreign-key order.
5. Upload private photos and compare checksums, then attach `storage_path` to each photo row.
6. Set the per-organization asset counter to the highest migrated `CHG-xxxx` suffix, including gaps.
7. Compare table counts, foreign keys, UUIDs, selected QR Code scans, sample photos and audit history. Any failed record is a rollback blocker.
8. Keep SQLite and backup available throughout verification; no destructive cutover until acceptance.

### Phase 5 — offline-first sync (**not started**)
Implement local outbox, idempotent commands, network retry, sequence checks and conflict resolution. Do not treat PostgreSQL realtime events as a replacement for reliable offline synchronization. Complete multi-device tests before enabling simultaneous writes.

## Important operational limits
Supabase Free project billing quote is US$0/month at creation, but project activity, available storage/network quotas, inactivity pauses and future plan changes require monitoring. Use an approved data-retention and backup policy. Remote database availability must not be confused with successful Android migration.

## Further references
- [Supabase RLS documentation](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Securing the Data API](https://supabase.com/docs/guides/api/securing-your-api)
- [Supabase Storage access control](https://supabase.com/docs/guides/storage/security/access-control)
- [Project codebase map](../project-map.md)
