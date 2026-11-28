# ADR 0007: Instants with precision, and a narrow printed-hour parser

Status: Accepted 2026-11-28.

## Context

FR 2026-21420 prints 'no later than 5 p.m. Eastern Standard Time on December 15, 2026' while Regulations.gov closes the same docket at 2026-12-16T04:59:59Z, which is 11:59:59 p.m. Eastern. A date-only model plans 6 h 59 min 59 s late, and a UTC date is a day late.

## Decision

closes_at timestamptz with closes_precision (instant or day) and closes_raw. A day claim is built explicitly at 23:59:59 Eastern with change(hour: 23, min: 59, sec: 59), never end_of_day, and a CHECK enforces it with AT TIME ZONE 'America/New_York'. PrintedHour reads 'N[:MM] a.m./p.m. Eastern [Standard|Daylight] Time' in the dates sentence that names the close date; anything it misses falls back to day with a visible time_not_read note. config.time_zone is 'Eastern Time (US & Canada)' and storage stays UTC. Every SQL day calculation goes through one scope that converts with AT TIME ZONE 'America/New_York'.

## Alternatives rejected

Date-only closes_on; a general natural-language date library; casting timestamptz to date.

## Consequences

A narrow pattern never invents an hour. end_of_day would store 23:59:59.999999 and break the same-instant rule. A spec checks the 'close today' tile at 11:30 p.m. and 12:30 a.m. Eastern in January and July.
