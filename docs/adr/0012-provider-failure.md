# ADR 0012: Bounded retries, per-request isolation, no circuit breaker

Status: Accepted 2026-11-28.

## Context

Solid Queue has no automatic retry. The Federal Register failed single-document reads for 2026-24021 and 2026-22812 for reasons nobody could see. At two or three requests an hour, a circuit breaker protects nothing.

## Decision

Each request records its own fetch row and the run continues. Timeouts (10 s), connection errors and 5xx record failed; the job raises Sources::Unavailable only when a window read failed or left an ok body unapplied (a lock timeout or another database error, after which the run goes on to the next agency; amended 2026-11-30), retried by retry_on with 3 attempts and polynomially_longer. A 429 records rate_limited and ends the run. A malformed body applies nothing and stays for bin/rails sources:reparse[FETCH_ID]. A failed multi-number backfill retries the numbers singly; a number that fails 3 times in a row is skipped for 24 hours and shown on the Sources page. Each run logs one line: source, mode, requests, a count for each fetch status, applied, refused.

## Alternatives rejected

faraday-retry with a database-backed circuit breaker.

## Consequences

One bad document cannot fail a batch every hour. The Sources page shows failed executions as well as fetch statuses, so a stuck job is visible.
