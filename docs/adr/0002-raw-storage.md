# ADR 0002: Store every response before parsing, append-only

Status: Accepted 2026-11-28.

## Context

Replay, reparse after a parser fix and the offline demo all need the exact bytes a provider sent. A crash between storing and applying must not hide a body forever.

## Decision

fetches stores every response before parsing: source, mode (window, sweep, backfill), request_key (the query with any key removed), status NOT NULL CHECK IN (ok, unchanged, failed, rate_limited, malformed, regressed), http_status, body bytea, body_sha256 char(64) with CHECK (body IS NULL OR body_sha256 = encode(sha256(body), 'hex')), counters, applied_at (only on an ok fetch), replayed_from_id, fetched_at NOT NULL. A trigger forbids DELETE and, using IS DISTINCT FROM, any change to body, body_sha256, source, mode, request_key or fetched_at; status may move only from ok to malformed or regressed; applied_at may be set once. A 200 is recorded as unchanged only when its SHA-256 matches the last body for that request_key that was applied. The stale banner counts applied fetches only.

## Alternatives rejected

Parse and discard; text or jsonb bodies; UNIQUE (source, body_sha256); comparing against the last stored body whether or not it was applied.

## Consequences

Storage grows with every changed body (small at two agencies). bytea keeps the hash tied to the bytes and records a garbage response as malformed instead of failing the insert. TRUNCATE bypasses row triggers, so the guarantee protects against application bugs, not the table owner. Requires structure.sql (ADR 0020).
