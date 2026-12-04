# ADR 0019: No hosting yet

Status: Accepted 2026-11-28.

## Context

A public repository that runs offline is enough to show the app. A deploy costs hours and money.

## Decision

rails new ... --skip-kamal. A public GitHub repository whose bin/setup --skip-server && bin/demo runs offline from recordings. The generated Dockerfile stays. Hosting can come later.

## Alternatives rejected

Deploying to a VPS; keeping an unused Kamal config.

## Consequences

Once a capture is committed, anyone can run the demo with no key and no network. There's no unused deploy config to maintain.
