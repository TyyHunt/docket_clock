# Scaling

Docket Clock reads two agencies, CMS and FDA, which held a few dozen open dockets between them on November 27, 2026. These notes cover what the app costs at that size and what would have to change at 10 and 100 agencies. Nothing here has been run at scale.

## Requests

| Read | When | Requests |
|---|---|---|
| Federal Register window | minute 7, hourly | 1 per agency, plus a page per 100 open documents |
| Regulations.gov window | minute 37, hourly | 1 per agency, plus a page per 250 open documents |
| Federal Register lookups by number | minute 47, hourly | 1 per 20 missing numbers, usually 0 or 1 |
| Regulations.gov docket rereads | 3:17 a.m. Eastern, and after a window misses an open document | 1 per open docket, plus a page per 250 documents in it |

For two agencies that comes to about 5 requests an hour and a few dozen at night. Only Regulations.gov counts against a limit, 1,000 requests an hour per api.data.gov key. The Federal Register publishes none.

## Window and sweep

The window rereads every open comment period each hour, with no watermark, so a missed run costs nothing and nothing can drift (ADR 0003). It can't see a document that a correction moves out of the window, which is what the sweep is for: a full reread of each open docket, nightly and whenever a complete window misses a document that should still be open (ADR 0013). Only a complete read can mark a document gone.

## Stored bodies

Every new response body is kept as it arrived. A body identical to the last one applied for the same request isn't stored again, so the bodies grow with changes, not with reads. The `fetches` rows themselves grow with every read, a few thousand a month at two agencies, and the database refuses to delete them (ADR 0002). Keeping them for years would mean partitioning `fetches` by month and archiving old partitions, which would need a new decision record.

## At 10 agencies

- Requests: about 20 to 40 an hour, and a few hundred docket rereads a night, still well inside one key's 1,000 an hour.
- Runs: each run reads its agencies one after another with 10-second timeouts. Ten slow agencies can approach the 15 minutes a run may hold its slot, so the nightly sweep would spread its dockets over several runs.
- Writes: every apply takes one advisory lock, so applies run one at a time. At this size that's seconds an hour.
- Queries: the board, at a few thousand dockets, starts using the `(status, plan_closes_at)` index instead of a full scan. The freshness query over `fetches` wants its own index (see `docs/performance.md`).

## At 100 agencies

- Requests: hundreds an hour from the windows and thousands of docket rereads a night. The sweep would exceed one key's hourly limit and has to be spread over the day or split across keys.
- Runs: one job per agency rather than one per source, so a slow agency doesn't hold up the rest. The single-flight key would become source, mode and agency.
- Writes: the single apply lock is what keeps event ids in commit order for the feed (ADR 0009). At this size it becomes the bottleneck worth measuring first. Splitting it would mean giving up the single ordered feed, or ordering events by another means.
- Board: one page of every docket stops being useful. It would need paging and a default filter.
