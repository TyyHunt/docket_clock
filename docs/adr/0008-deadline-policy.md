# ADR 0008: DeadlinePolicy is one pure class

Status: Accepted 2026-11-28.

## Context

The rules that pick a deadline are the heart of the product and the part a reviewer will probe first.

## Decision

DeadlinePolicy.call(links, now:) has no database access. It applies set-asides S1 to S5 per link, then docket rules D1 to D7 in order, and plans against the earliest usable instant after now. One table-driven spec builds each row with a plain link(...) helper, passes now: explicitly, includes a boundary row where an instant equals now, and reruns every row with its links reversed and shuffled, expecting the same result.

## Alternatives rejected

A configurable rules table; precedence by source.

## Consequences

Twelve rules fit on one screen and one spec that runs in milliseconds. The earliest future instant is the safe plan for someone filing a comment. It doubles as the pairing kata.
