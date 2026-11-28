# ADR 0010: A pull feed and a standalone consumer, no webhooks this week

Status: Accepted 2026-11-28.

## Context

The event-driven mark needs an event crossing a real process boundary with at-least-once delivery into an idempotent reader.

## Decision

GET /api/v1/events?after=N and bin/consumer (standard-library Ruby) that applies an event only when its id exceeds the docket's stored id, then writes state and cursor together through a temporary file and File.rename. Push webhooks are not built this week; they are first in line afterwards.

## Alternatives rejected

A transactional outbox with signed webhooks, a deliveries table and a receiver.

## Consequences

Delivery state lives with the consumer; no signing, delivery table or retry scheduler. A crash anywhere replays from the saved cursor to the same result.
