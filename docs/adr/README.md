# Architecture decision records

Every record was accepted on 2026-11-28 and is in effect on `main`; 0001 was amended on 2026-11-29 and 0012 on 2026-11-30. Format after Michael Nygard's ADRs: context, decision, alternatives, consequences.

| ADR | Title |
|---|---|
| [0001](0001-context-boundary.md) | Two contexts and a boundary spec |
| [0002](0002-raw-storage.md) | Store every response before parsing, append-only |
| [0003](0003-idempotent-ingestion.md) | Natural keys and full window rereads |
| [0004](0004-late-write-guard.md) | A version pair guards every claim write |
| [0005](0005-regression-guard.md) | Refuse a response that is entirely older |
| [0006](0006-link-model.md) | The docket is the unit, linked by stored rows |
| [0007](0007-time-model.md) | Instants with precision, and a narrow printed-hour parser |
| [0008](0008-deadline-policy.md) | DeadlinePolicy is one pure class |
| [0009](0009-event-cursor.md) | One advisory lock makes the event id a safe cursor |
| [0010](0010-pull-feed.md) | A pull feed and a standalone consumer, no webhooks this week |
| [0011](0011-sync-job.md) | One SyncJob, single-flight per source and mode |
| [0012](0012-provider-failure.md) | Bounded retries, per-request isolation, no circuit breaker |
| [0013](0013-read-path.md) | List endpoints only, with a defined 'complete' read |
| [0014](0014-api-shape.md) | A read-only, versioned JSON API |
| [0015](0015-authentication.md) | Generator sessions for people, digested bearer tokens for programs |
| [0016](0016-hotwire.md) | Two frames, morph refresh, two Stimulus controllers |
| [0017](0017-tests.md) | Test-first slices on recorded real responses |
| [0018](0018-versions-and-gems.md) | Current versions, Rails defaults, four added gems |
| [0019](0019-hosting.md) | No hosting this week |
| [0020](0020-structure-sql.md) | Schema format is structure.sql |
| [0021](0021-one-database.md) | Solid Queue lives in the primary database |
| [0022](0022-clock-and-demo.md) | One clock seam and one demo switch |
