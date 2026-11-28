# ADR 0005: Refuse a response that is entirely older

Status: Accepted 2026-11-28.

## Context

A cached or stale read can roll a docket back. In a separate read, openFDA's shortages feed reported four different last-updated dates across reads on one day (cause unverified), so a provider can serve an older snapshot after a newer one.

## Decision

A response in which at least one record matches a stored claim and every match has an older version pair (ADR 0004) is stored as regressed and not applied. Mixed responses apply record by record and count refusals.

## Alternatives rejected

Compare the page's newest modify date with the stored maximum.

## Consequences

The open window drops records every day, so a page maximum can fall on a fresh read; 'every match older' cannot happen on a fresh read.
