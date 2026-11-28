# ADR 0011: One SyncJob, single-flight per source and mode

Status: Accepted 2026-11-28.

## Context

Overlapping runs waste requests. Solid Queue's concurrency control expires after a duration that defaults to 3 minutes, and a discard keyed on source alone would drop the on-vanish sweep the window job enqueues.

## Decision

SyncJob(source, mode) declares limits_concurrency to: 1, key: ->(source, mode) { "#{source}:#{mode}" }, duration: 15.minutes, on_conflict: :discard. config/recurring.yml has one entry each: Federal Register window hourly at minute 7, Regulations.gov window hourly at minute 37, and the sweep at '17 3 * * * America/New_York'. A spec asserts the declared limit, key, duration and on_conflict and parses every recurring entry.

## Alternatives rejected

One job per endpoint; Sidekiq with Redis; a key on source alone.

## Consequences

A dropped duplicate run costs nothing because the next run rereads the window. A window and a sweep of one source can overlap safely because both take the apply lock. The test adapter cannot prove discard behaviour, so the spec checks the declaration, not the runtime effect.
