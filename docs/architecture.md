# Design notes

## Dependency flow

Presentation → Riverpod composition → ProductionRepository contract → offline repository → Drift and Supabase RPC. Workflow and models are pure Dart (UUID generation only), independent of the UI and network.

Supabase primary store:

```mermaid
erDiagram
  ROLES ||--o{ PROFILES : assigns
  ROLES ||--o{ ROLE_PERMISSIONS : grants
  PRODUCTS ||--o{ PRODUCTION_PLANS : plans
  PROFILES ||--o{ PRODUCTION_PLANS : creates
  PRODUCTION_PLANS ||--|| BATCHES : produces
  PRODUCTION_PLANS ||--o{ PRODUCTION_MATERIALS : requires
  MATERIALS ||--o{ PRODUCTION_MATERIALS : references
  PRODUCTION_PLANS ||--o{ MANPOWER_ASSIGNMENTS : assigns
  PRODUCTION_PLANS ||--o{ SAMPLE_OUTPUTS : samples
  PRODUCTION_PLANS ||--o| EXPORT_DETAILS : exports
  PRODUCTION_PLANS ||--o{ ACTIVITY_LOGS : audit
```

The JSON snapshot is an aggregate read model for offline hydration. SQL child tables remain queryable independently (material requirements, batch traceability, manpower, sample outputs and audit). All updates are in one RPC transaction. No direct client domain-table writes. New bounded contexts should not write snapshot JSON directly; expose domain commands/events or transactional SQL adapters with narrowly scoped privileges.

## Sync sequence

1. User submits command. Local authorization + workflow validation runs.
2. Drift transaction stores optimistic snapshot with bumped version and durable outbox command.
3. On refresh, repository submits each command with idempotency key and expected version.
4. Server gets verified active user and permission. Advisory locks serialize commands and plans. Server validates business constraints, increments version, persists aggregate projection and log.
5. Server response replaces clean local snapshot. A duplicate operation returns its original response. Pending local edits are not overwritten. Pull rehydrates remote changes.
6. Version mismatch / authorization / invalid command leaves pending queue intact, shown through sync indicator. User can reload server version with explicit data-loss confirmation.

## Production hardening backlog

- Implement encrypted cache or OS-approved managed-device storage; apply local retention and access policy; isolate shared device sessions.
- End-to-end postgREST and RLS tests for every role, SQL migration dry run, concurrency stress for code sequences/outbox, offline/online cross-user QA.
- Validate shelf life, formulas, packaging quantities, units, shift definitions, PI/expiry rules, timezone and QC release SOP with production and food safety teams.
- Add indexed incremental sync with cursor, tombstones/data retention, paged list queries, archive policy, conflict comparison and retry backoff.
- Implement configurable permission catalog in both client and server, prevent reviewer role abuse with audit and change history; use centralized company SSO/MFA if required.
- Add separate actual production/start/finish timestamps, final export event with shipment reference, approval identity and signed QC history.
- Add real BOM revision control and materials planning formulas instead of future stock inventory.
- Make workflow copy fully ARB-localized; add accessibility and visual tests. Upload optional photos using private Supabase Storage + per-plan access policies if needed.
