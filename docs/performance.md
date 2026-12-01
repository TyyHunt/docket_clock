# Performance

These numbers come from synthetic data. No capture existed when they were taken, and they should be taken again on real data after `bin/demo` has replayed the first one.

## Setup

PostgreSQL 18.7 on an Apple silicon Mac, inside a transaction that was rolled back afterwards: 300 dockets split between CMS and FDA, 600 claims, 600 links, 595 events and 20,600 fetch rows, about a month of hourly reads, most of them unchanged. Real data at two agencies is a few hundred dockets too, so the shape is close; the contents are made up.

## Results

`EXPLAIN (ANALYZE, COSTS OFF)`:

| Query | Plan | Time |
|---|---|---|
| Board table | sequential scan of `dockets`, then a sort | 0.4 ms |
| Closing today tile | sequential scan of `dockets` | 0.6 to 1.4 ms |
| Feed page, 100 events after an id | index scan of `events_pkey` | 0.03 ms |
| Last good read per website | sequential scan of 20,600 `fetches` rows | 3.6 ms |
| Federal Register numbers to look up | hash joins over sequential scans | 0.4 ms |

## Reading them

- 300 dockets fit in 16 pages, so PostgreSQL reads them all rather than use the `(status, plan_closes_at)` index. At this size that's the faster plan, and the index starts to matter past a few thousand dockets.
- The feed is the query that has to stay fast as the table grows, and it walks the primary key from the cursor, so a page costs the same at event 1,000 as at event 10 million.
- `fetches` is the table that grows without limit, and the freshness check behind the board's banner scans all of it. At 20,600 rows that's 3.6 ms; at a year of reads it's still small, but it's the first query to fix. A partial index on `(source, fetched_at DESC) WHERE applied_at IS NOT NULL OR status = 'unchanged'` would make it two short index reads.

## Running it on real data

Replay the captures with `bin/demo`, open `bin/rails dbconsole`, and prefix each query with `EXPLAIN (ANALYZE, COSTS OFF)`:

```sql
SELECT "dockets".* FROM "dockets" WHERE "dockets"."status" != 'retired' ORDER BY dockets.status = 'closed', "dockets"."plan_closes_at" ASC, "dockets"."key" ASC;
SELECT "events".* FROM "events" WHERE "events"."id" >= 1 ORDER BY "events"."id" ASC LIMIT 100;
SELECT source, max(fetched_at) FROM "fetches" WHERE ("fetches"."applied_at" IS NOT NULL OR "fetches"."status" = 'unchanged') GROUP BY "fetches"."source";
```
