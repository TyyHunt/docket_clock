# ADR 0020: Schema format is structure.sql

Status: Accepted 2026-11-28.

## Context

The Rails migrations guide says db/schema.rb cannot express triggers and recommends the SQL format for them. Without it, a fresh clone loads a database with no append-only triggers and the guarantees in ADR 0002 and ADR 0009 silently disappear.

## Decision

config.active_record.schema_format = :sql from S3, db/structure.sql committed. CI uses the PostgreSQL 18 client and fails if migrating changes structure.sql. bin/setup loads the schema with db:prepare. Migrations that add tables are serialised through one session to avoid structure.sql conflicts.

## Alternatives rejected

db/schema.rb with triggers recreated by a rake task.

## Consequences

structure.sql churns if pg_dump versions differ across machines, so the client major is pinned and checked.
