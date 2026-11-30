# ADR 0021: Solid Queue lives in the primary database

Status: Accepted 2026-11-28.

## Context

Rails 8 generates separate cache, queue and cable databases for production. The design needs PostgreSQL as the only shared state, a sweep enqueued after the apply commit, and a demo reset that covers everything.

## Decision

Solid Queue and Solid Cache tables live in the primary database in every environment, using the single-database setup the Solid Queue 1.7.2 README describes: the generated db/queue_schema.rb and db/cache_schema.rb became ordinary migrations, the schema files were deleted, config.solid_queue.connects_to was removed, and cache.yml names no database, so Solid Cache uses the primary connection. config.active_job.queue_adapter is :solid_queue in development and production and :test in test. Solid Cable is not used and its gem is removed; production Action Cable runs the async adapter and db/cable_schema.rb is gone.

## Alternatives rejected

The generated multi-database production layout.

## Consequences

One structure.sql, one reset, one connection pool. Queue tables share the primary's load, which is trivial at this volume.
