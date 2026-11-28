# ADR 0004: A version pair guards every claim write

Status: Accepted 2026-11-28.

## Context

Reads can arrive late or be replayed, and GSA says agency fields can change without notice, possibly under an unchanged lastModifiedDate. One multi-row ON CONFLICT DO UPDATE cannot touch the same row twice (cardinality violation), and offset paging can repeat a record.

## Decision

Each claim carries (provider_modified_at, fetched_at), both NOT NULL. provider_modified_at is LEAST(lastModifiedDate, fetched_at) for Regulations.gov and fetched_at for the Federal Register. Dockets::Apply collapses each batch to one row per (source, source_id), keeping the greatest pair, then runs INSERT ... ON CONFLICT (source, source_id) DO UPDATE ... WHERE (claims.provider_modified_at, claims.fetched_at) < (EXCLUDED.provider_modified_at, EXCLUDED.fetched_at) RETURNING id. Rows RETURNING omits are classified from a pre-read: an equal pair is unchanged, an older pair is refused and counted.

## Alternatives rejected

Last write wins; a Ruby-only comparison; a strict < on lastModifiedDate alone (refuses silent agency edits forever); <= on one timestamp (lets an older fetch with the same stamp overwrite newer content).

## Consequences

The database refuses an older write even from a code path that skips the lock. A newer modify time wins; the same modify time with a newer fetch wins; an older fetch loses. One hand-written SQL statement Ty must explain line by line. The batch reaches it as one jsonb parameter read by jsonb_populate_recordset, so no VALUES list is built from strings, and timestamps travel with microseconds so the stored pair equals the pair compared.
