# ADR 0013: List endpoints only, with a defined 'complete' read

Status: Accepted 2026-11-28.

## Context

For FDA-2026-D-11783-0009 the Regulations.gov list endpoint gave 2026-10-29T03:59:59Z while the detail endpoint gave null, at the same modify time. A window alone cannot see a record that a correction moves out of it.

## Decision

The app reads the Regulations.gov list endpoint (window by agency, sweep by docket) and the Federal Register search and by-number endpoints. A window read is complete only if every page returned ok through the last page and none hit page 20; any failure makes the run incomplete and disables gone and sweep inference. Claims missing from a complete window queue a sweep of their docket after commit; a complete sweep that also misses a claim sets gone_at, and a claim that reappears clears it.

## Alternatives rejected

Mixing list and detail endpoints; reading the window alone.

## Consequences

A transient failure cannot write a false 'gone'. docs/providers.md records the detail read as evidence, not as input.
