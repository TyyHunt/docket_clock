# ADR 0001: Two contexts and a boundary spec

Status: Accepted 2026-11-28.

## Context

Provider code (HTTP, JSON, quirks) changes for reasons that have nothing to do with how a deadline is chosen. Mixing them makes both harder to test and to defend.

## Decision

Two namespaced contexts under app/models: Sources (transport, clients, parsers, PrintedHour, Fetch) and Dockets (Claim, Docket, DocketClaim, Event, ClaimData, DeadlinePolicy, Apply, Clock). Sources calls Dockets.apply with ClaimData values; Dockets never sees a payload, a URL or a Sources constant. spec/boundary_spec.rb (about 25 lines) fails on Net::HTTP, JSON.parse or Sources:: outside app/models/sources, and on pg_advisory or an Event write outside app/models/dockets/apply.rb.

## Alternatives rejected

Packwerk 3.3.1 packs under app/packs with package.yml files; one flat models folder.

## Consequences

No gem and no configuration; the rule is a spec Ty can read in a minute. It checks text, not constant resolution, so a determined bypass is possible; review catches it.
