# ADR 0022: One clock seam and one demo switch

Status: Accepted 2026-11-28.

## Context

The demo freezes time across Puma and the Solid Queue process, which Rails test helpers cannot do. The clamp in ADR 0004, the stale banner and the D2 closing rule all depend on 'now'.

## Decision

Dockets::Clock.now reads a demo_clock settings row when present, else Time.current; DeadlinePolicy, Apply, jobs, the banner and views all use it, and nothing in app code calls travel_to. bin/demo writes the row, starts no job worker, and refuses to run unless RAILS_ENV is development and the database name ends in _development, printing the database it will reset. Pure classes take now: explicitly; specs use travel_to, which TimeHelpers undoes after each example.

## Alternatives rejected

Timecop or travel_to in development; an environment variable read per process.

## Consequences

Replay is deterministic and the demo cannot wipe a database it should not touch. One extra table with one row.
