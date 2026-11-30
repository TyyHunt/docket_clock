# ADR 0014: A read-only, versioned JSON API

Status: Accepted 2026-11-28.

## Context

An integrations engineer needs dockets and the change feed; nothing in scope needs a write.

## Decision

Api::V1::BaseController inherits ActionController::API. Resources: GET /api/v1/dockets?agency=&status=&after=&limit= and GET /api/v1/events?after=&limit=, both returning {"<items>": [...], "next_after": N} keyed on id (keyset), plus GET /api/v1/dockets/:id. URL versioning, additive change only within v1. Errors are application/problem+json (RFC 9457) with type about:blank and the HTTP phrase as title, through rescue_from for not-found and bad parameters and a catch-all /api/v1/* route. A query string Rails cannot parse (400) and an unexpected error (500) get Rails' standard responses; covering them would need a custom exceptions_app. rate_limit to: 120, within: 1.minute, by: the token id, scope: "api/v1" so every endpoint shares the count, store: an explicit ActiveSupport::Cache::MemoryStore, with: a proc that sets Retry-After: 60 and renders problem+json 429. api_tokens.last_event_id stores the after the consumer sends, so lag is head minus acknowledged cursor.

## Alternatives rejected

Offset pagination; ad hoc error JSON; rack-attack; write endpoints; storing next_after at response time.

## Consequences

The default rate_limit store is the global cache, which is a null store in test, so the explicit store is what makes the 429 spec meaningful. The memory store is per process; a hosted multi-process deploy would switch it to Solid Cache.
