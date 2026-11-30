# ADR 0019: No hosting this week

Status: Accepted 2026-11-28.

## Context

Ty's direction on his last portfolio project was a public GitHub repository first. A deploy costs hours and money.

## Decision

rails new ... --skip-kamal. A public GitHub repository whose bin/setup --skip-server && bin/demo runs offline from recordings. The generated Dockerfile stays. Hosting is Ty's decision after day 7.

## Alternatives rejected

Deploying to a VPS during the build week; keeping an unused Kamal config.

## Consequences

A reviewer runs the demo with no key and no network. No placeholder deploy config invites a defence question about unused lines.
