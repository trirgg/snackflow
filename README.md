# SnackFlow — Production Planning & Tracking

Flutter source project for Siip & Ah snack-factory production. Feature-first architecture, Material 3 UI, Riverpod, Drift offline persistence and Supabase backend. **Inventory Management is intentionally out of scope.**

> Status: development starter / functional MVP source, not certified for live factory operation. Flutter SDK and a running Supabase instance were unavailable in the authoring environment. The code has not been compiled or acceptance-tested. Shelf-life values, materials, product variants and amounts are illustrative; confirm against the factory's approved master specifications before using operationally.

## 1. Run the local demo

Prerequisites:
- Install the current Flutter stable SDK, Android Studio (Android), or macOS + Xcode (iOS).
- Run `flutter doctor` and resolve SDK/device issues.
- Python 3 and Bash (on Windows use WSL/Git Bash for bootstrap, or follow manual steps).

```bash
cd snackflow
bash scripts/bootstrap.sh
flutter devices
flutter run
```

Bootstrap generates the Android and iOS platform runners using your installed Flutter SDK, configures internet permission and password-recovery URL scheme, installs dependencies, generates Drift classes, formats, analyzes and runs tests. The archive intentionally does not contain generated platform runners, generated Drift code, a locked dependency set, an APK or an IPA. If setup stops, resolve the reported error and rerun. A development machine must be able to reach pub.dev.

Manual alternative:
1. In a temporary directory run `flutter create --platforms=android,ios --org io.snackflow --project-name snackflow snackflow`.
2. Copy generated `android/`, `ios/` and `.metadata` to this project (do **not** overwrite `lib/` or `pubspec.yaml`).
3. Run `python3 scripts/configure_platforms.py`.
4. Run `flutter pub get`, `dart run build_runner build --delete-conflicting-outputs`, `dart format lib test`, `flutter analyze`, `flutter test`, then `flutter run`.

### Demo accounts

Without Supabase defines, the app uses local demo mode (8 sample plans, six role accounts, one shared demo workspace in Drift).

| Role | Email |
|---|---|
| Super Admin | superadmin@demo.snackflow.id |
| Production Planner | planner@demo.snackflow.id |
| Supervisor Produksi | supervisor@demo.snackflow.id |
| Warehouse | warehouse@demo.snackflow.id |
| QC | qc@demo.snackflow.id |
| Viewer | viewer@demo.snackflow.id |

Password for all seeded demo accounts: **Demo123!**. Tap a role from the login page for quick evaluation. Demo user records are stored locally; demo credentials are not production security. For a clean demo reset, clear the app data.

## 2. Connect to Supabase

A real backend is not provisioned automatically. Use a fresh project and development/staging environment first.

1. In Supabase SQL Editor, run all of `supabase/migrations/202612190001_production.sql` once. It creates normalized tables, constraints, role/permission seed data, example catalogs, RLS and the authoritative RPC. Alternatively use the Supabase CLI: `supabase link --project-ref YOUR_PROJECT_REF` and `supabase db push`.
2. Create the first Auth user via the Supabase dashboard (Authentication → Users). Set a strong, unique password. Disable public sign-up in Auth settings and configure the email provider for your organization.
3. In SQL Editor, create a matching admin profile. Replace the email with your actual first admin email:

   ```sql
   insert into public.profiles (id,name,email,role,active)
   select id,'Factory Administrator',email,'superAdmin',true
   from auth.users
   where email='admin@your-company.example';
   ```

4. Deploy the privileged user management Edge Function using Supabase CLI:

   ```bash
   supabase functions deploy manage-user
   ```

   It verifies the bearer token with Auth, checks the active administrator profile and uses the backend's service-role credential to provision users. Never put a service-role secret in Flutter. Configure error monitoring; user creation and profile creation are compensated on error but not one cross-service transaction.
5. Supabase Authentication → URL Configuration: add `io.snackflow.app://login-callback` as an allowed redirect; configure reset password emails. Bootstrap configures Android/iOS handlers. Test the entire recovery flow on real devices.
6. Launch the app using public/anon credentials:

   ```bash
   flutter run \
     --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
     --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
   ```

   Do not embed DB passwords or private API keys. Public anon key is designed to be distributed with a client whose permissions are enforced by RLS.
7. Log in as the bootstrap admin, create planner/warehouse/supervisor/QC/viewer accounts, log out and exercise each role separately. Verify the permissions matrix and `supabase/tests/security_checks.sql`.

To build after verification:
- Android: `flutter build apk --release` with the same defines (configure upload signing before a production release).
- iOS: `flutter build ipa --release` with the same defines on macOS, using your Apple Developer signing configuration.

## 3. Production workflow

| Current → next | Who | Gate |
|---|---|---|
| Draft → Material Checking | Planner | Plan exists |
| Material Checking → Material Ready | Warehouse | Every assigned material Ready; nonempty list |
| Material Ready → Manpower Assigned | Planner | At least one assigned worker |
| Manpower Assigned → In Production | Supervisor | Sequential status |
| In Production → Sample Output | Supervisor / QC | At least one sample |
| Sample Output → QC Approved | QC / Supervisor | Latest sample has Pass |
| QC Approved → Ready to Export | Supervisor | Pass + positive final quantity + export details |
| Ready to Export → Exported | Supervisor | Sequential status |

Super Admin can do all workflow actions. Planner can assign materials/quantity and manpower; warehouse can only change material readiness and notes. QC/Supervisor can input sample and review pending/conditional samples to Pass / Fail / Conditional. Failed or conditional samples prevent QC approval until the latest sample passes. Exported batches are read-only. Status, material changes and reviews are logged.

Create a plan → add required materials → mark checking → switch to warehouse for physical readiness → planner assigns workers → supervisor starts production → add sample → mark sample output → pass/approve QC → fill export details → Ready to Export → Exported. Run through this sequence with any of the demo roles; switching roles requires logout/login.

## 4. Data & sync design

- App UUIDs are generated on-device. Batch code in demo is e.g. `SIP-261219-001`; production sync assigns server-side code atomically by product prefix and date. Unsynced new plans display a clearly identifiable `TMP` code. Use final code for print/traceability only after successful sync.
- Production and Exp dates are planned-date snapshots. The server overrides Exp with approved product master shelf life. Changing actual production date or approving exceptions is not implemented. Do not assume example shelf life is a food safety determination.
- Drift stores JSON snapshot + ordered pending command queue atomically. In cloud mode caches are scoped to authenticated user ID, demo scope is separate.
- Sync runs on initial session, refresh, network-reconnect, app foreground timer (30 s), and after local edits. Each command contains an operation UUID and expected version. Server RPC validates identity, role, transition, master references and quantity, and responds with authoritative snapshot. Retries are idempotent. Concurrent edits reject stale versions. A failed command remains pending; resolve conflict on the detail screen by explicitly discarding that plan's unsynced commands and reloading server version.
- First login, master-catalog fetch and password recovery require connectivity. Subsequent edits require a previously available session/catalog. Offline session restoration uses locally cached profile if network unavailable; server revalidates all mutations. An account revoked while offline can still access its existing local cache until online validation. Demo and local data are not encrypted by the app; configure device policies/encrypted storage and retention before real rollout.
- Foreground sync only, no OS background job, multi-device merge UI, retry backoff or push notifications. One failing command blocks later commands in the same user's ordered queue until resolved. Paginated pull currently reloads all plans and retains cached rows; implement incremental sync/tombstones when adding deletion and large datasets.
- Server RLS denies direct writes from mobile; writes must go through a security-definer RPC with explicit ACL. Activity author and timestamps are generated by server. A normalized relational projection and aggregate snapshot are committed in one transaction. Master tables can be managed securely in Supabase; no in-app master-data editor yet.

## 5. Features and limitations

- Screens: login/recovery, dashboard, production lists/filter/sort, create/edit Draft, batch detail/timeline, material checklist/bulk ready, manpower, sample/QC review, export details, activity log, reports, profile, user admin.
- Android/iOS responsive layout: bottom bar on phone; navigation rail on wide display. System/light/dark themes and persistent language setting. Material strings and common navigation are localized for Indonesian and English; several specialist/workflow labels remain English and validation errors Indonesian. For complete localization move strings into ARB resources and use Flutter gen-l10n.
- Reports produce real XLSX and PDF then use platform share/save. Reports currently export all cached plans, not the current list filters.
- In-app account management: create user, change display name, assign one of six roles and activate/deactivate. Flexible role-permission tables on server; adding new roles or changing permission mappings requires updating the client enum/permission mapping as well. Admin does not edit role definitions dynamically from UI. An existing user's email is immutable in this UI.
- Optional sample photo upload, manpower overload rules, QR/barcode labels, and actual-date capture omitted. Material shortage means *checklist not ready*, not a live stock calculation. No Inventory module or stock deduction.
- Not yet verified with Flutter compiler, emulators, SQL migration execution, email recovery, Supabase integration or physical device offline conditions. Start with dev/staging and run the included tests. See `docs/acceptance.md` for checklist.

## 6. Folder layout

```text
lib/
  main.dart
  app/                     # composition, sessions, preferences, Riverpod
  core/
    auth/                  # demo and Supabase auth/profile adapter
    db/                    # Drift snapshots + transactional outbox
    theme/                 # brand palette + status badges
  features/
    production/
      domain/              # models, permissions, workflow
      data/                # repository interface, offline-first adapter, demo catalog
      presentation/        # list, form, detail, shared widgets
    dashboard/
    admin/
    reports/
    settings/
supabase/
  migrations/              # tables, triggers/RPC, seed, access policies
  functions/manage-user/   # protected user provisioning
  tests/                   # SQL structural security assertions
test/                      # domain and offline store tests
scripts/                   # platform bootstrap
docs/                      # architecture & acceptance checklist
```

## 7. Future Inventory Management (no refactor of production workflow required)

Use existing stable `materials.id` and `production_materials.material_id` as FKs. Do not set stock based on checklist status. Add a separate Inventory bounded context and repository supporting locations, material lots, reservations, receipt/issue, adjustments and immutable stock movements. Use transactions and lot traceability. Create reservation commands linked to plan and material item; expose inventory availability to Production through a read-only interface. Connect the Material Ready gate to actual authorized reservation/issue policy when business rules are finalized. The nullable `current_stock` is merely an extension placeholder; an eventual ledger-derived projection is preferred over manual stock updates.

See `docs/architecture.md` and `docs/acceptance.md`.
