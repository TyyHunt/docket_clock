# ADR 0010: A pull feed and a standalone consumer, no webhooks yet

Status: Accepted 2026-11-28.

## Context

Integrations need change events that cross a process boundary, delivered at least once to a reader that can apply one twice safely.

## Decision

GET /api/v1/events?after=N and bin/consumer (standard-library Ruby) that applies an event only when its id exceeds the docket's stored id, then writes state and cursor together through a temporary file and File.rename. Push webhooks are not built; they are first in line.

## Alternatives rejected

A transactional outbox with signed webhooks, a deliveries table and a receiver.

## Consequences

Delivery state lives with the consumer; no signing, delivery table or retry scheduler. A crash anywhere replays from the saved cursor to the same result.
