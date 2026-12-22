# Verification checklist

## Automated tests included (not executed in authoring environment)

- `flutter test test/workflow_test.dart`: role restrictions, sequential state, material gate, manpower gate, fail/pass, export gate, serialization and audit.
- `flutter test test/offline_repository_test.dart`: demo seed, persistent updates, scope isolation and local command queue.
- `supabase/tests/security_checks.sql`: structural RLS/write privilege/batch uniqueness checks. Run after migration.

## Manual staging test matrix

| ID | Scenario | Expected |
|---|---|---|
| A1 | Wrong credentials / inactive user | Clear error, no dashboard access |
| A2 | Planner creates 800 kg plan with invalid dates, then correct dates | Invalid rejected; Draft with batch/Exp created |
| A3 | Planner attaches materials; attempts to mark ready | Assignment allowed, readiness not allowed |
| A4 | Warehouse logs Partial and Ready (bulk) | Gate blocked until every material is Ready; quantity locked |
| A5 | Planner assigns workers and transitions | No transition before worker assignment |
| A6 | Supervisor tries to skip status | UI/RPC rejects |
| A7 | Supervisor enters sample; QC marks Fail | QC Approved blocked; fail alert appears |
| A8 | QC reviews new pending sample as Pass | Latest pass enables QC Approved |
| A9 | Supervisor tries Ready to Export without info | Rejected; accepted after final qty & packaging |
| A10 | Mark Exported then attempt edit | Read-only batch |
| A11 | Viewer attempts underlying mutation API | RPC denies; dashboard/reports read-only |
| A12 | Super Admin creates/deactivates user | Auth/profile linked, inactive remote commands denied |
| A13 | Network disabled after login; add sample; relaunch | Data/outbox persists, pending badge visible |
| A14 | Reconnect and replay same op UUID | Only one server update; code authoritative |
| A15 | Two users edit same plan offline; sync both | Second stale version rejected; no silent overwrite |
| A16 | Create two plans with same prefix/date simultaneously | Unique final sequence numbers |
| A17 | Pull refresh, XLSX/PDF exports | Download/share valid report, data matches local plans |
| A18 | Switch theme, language, rotate/tablet | No overflow; preferences persist; note partial string localization |
| A19 | Password recovery link on Android/iOS | Opens app recovery view; new password can login |
| A20 | RLS direct table writes with anon/authenticated client | Denied; user can read own profile only unless admin |

Review every failed item before production. Use actual test devices and staging Supabase project.
