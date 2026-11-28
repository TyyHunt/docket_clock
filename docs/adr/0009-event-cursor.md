# ADR 0009: One advisory lock makes the event id a safe cursor

Status: Accepted 2026-11-28.

## Context

A consumer that reads events after an id must never miss one. With concurrent writers, a sequence id can commit out of order: a reader sees 2 before 1 commits, moves its cursor to 2 and skips 1 forever.

## Decision

events is append-only with a sequence-backed bigint id (cache 1), a kind CHECK and a full-state jsonb payload, written only by Dockets::Apply inside the claim transaction after SET LOCAL lock_timeout = '30s' and pg_advisory_xact_lock(2664015410), the CRC32 of 'docket_clock.apply'. spec/models/dockets/apply_lock_spec.rb turns transactional tests off, runs two threads on their own connections with Queue handshakes, detects the waiter in pg_locks (locktype advisory, objid 2664015410, granted false) by polling with a 5-second deadline and no sleeps, and cleans up with TRUNCATE ... RESTART IDENTITY CASCADE. A deterministic control example without the lock shows a reader skipping an id. It passes 20 runs in a row locally and runs once in CI.

## Alternatives rejected

A one-row event_heads counter; filtering readers by transaction snapshot.

## Consequences

Id order equals commit order for every writer that takes the lock, and the boundary spec makes Apply the only writer. Rollbacks leave gaps, so consumers read 'after', never 'last + 1'. The lock also stops one source reconciling against half of the other's write.
