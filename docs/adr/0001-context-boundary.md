# ADR 0001: Two contexts and a boundary spec

Status: Accepted 2026-11-28.

## Context

Provider code (HTTP, JSON, quirks) changes for reasons that have nothing to do with how a deadline is chosen. Mixing them makes both harder to test and to change.

## Decision

Two namespaced contexts under app/models: Sources (Transport, Requests, Recorder, Sync, one parser per provider, PrintedHour, Fetch) and Dockets (Claim, Docket, DocketClaim, Event, ClaimData, DeadlinePolicy, Apply, Clock). Sources calls Dockets.apply with ClaimData values and the fetch row they came from; Dockets never parses a payload, builds a URL or names a Sources constant, and touches the fetch row only to record the apply on it (applied_at, the counters, regressed). spec/boundary_spec.rb (about 25 lines) fails on Net::HTTP or JSON.parse outside app/models/sources, on Sources:: in any other file under app/models, and on pg_advisory or an Event write outside app/models/dockets/apply.rb. Jobs and controllers sit above both contexts and may name Sources constants; SyncJob does, for retry_on Sources::Unavailable (amended 2026-11-29, when the job made the first rule conflict with ADR 0012).

## Alternatives rejected

Packwerk 3.3.1 packs under app/packs with package.yml files; one flat models folder.

## Consequences

No gem and no configuration; the rule is a spec you can read in a minute. It checks text, not constant resolution, so a determined bypass is possible; review catches it.
