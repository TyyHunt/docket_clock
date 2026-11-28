# ADR 0003: Natural keys and full window rereads

Status: Accepted 2026-11-28.

## Context

Regulations.gov's lastModifiedDate filter 'is in beta and may be removed' (GSA). Watermarks drift and are hard to recover.

## Decision

claims is UNIQUE (source, source_id) on the Federal Register document number and the Regulations.gov document id. Every run rereads the whole open comment window per agency; there is no watermark.

## Alternatives rejected

Incremental sync on lastModifiedDate with a stored watermark.

## Consequences

A rerun is harmless and nothing can drift. The window is bounded (Regulations.gov 20 pages of 250, Federal Register 2,000 results), so the cost is a few requests an hour.
