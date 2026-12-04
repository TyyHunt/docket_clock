# Runbook

Start at `/sources` for anything to do with reads. It shows each website's last good read, the reads of the last 24 hours by status, the newest failed jobs and the newest fetches, and each fetch has its own page with its error and the start of its body.

## A website is down or times out

The Sources page shows `failed` fetches. After three hours without a good read, an amber banner on the board names the website, and the board keeps its last good values, marked "as of" that read.

A failed window read makes the job raise, and Solid Queue tries it 3 times in all, further apart each time; after that the next hourly run tries again. A failed docket reread or lookup by number waits for its next run.

If it lasts, open a failed fetch to read the error and check the website itself.

## Rate limited

The Sources page shows a `rate_limited` fetch and when it last happened. The run stopped at the 429 and won't retry inside the hour. Regulations.gov allows 1,000 requests an hour per api.data.gov key.

Check that `REGULATIONS_GOV_API_KEY` holds a registered key, not `DEMO_KEY`, and that nothing else is using the same key.

## A body the parser refuses

The fetch is `malformed`. Nothing from it was applied, the board keeps its last good data, and the body is kept exactly as it arrived. Read the start of it on the fetch page, fix the parser, then apply the kept body again:

```sh
bin/rails "sources:reparse[FETCH_ID]"
```

That writes a new fetch naming the old one and keeping its read time, so a newer read still wins.

## A Federal Register number that keeps failing

The Sources page lists numbers skipped for 24 hours after failing 3 times running. Look the number up on federalregister.gov. If it isn't there, the docket cites it wrongly and nothing on this side will fix it. Otherwise the app tries again once the 24 hours pass.

## A deadline that moved

A newer version of a document replaces the old claim, and a moved deadline writes `docket.deadline_changed` with both times. When a document still open drops out of a complete read, its docket is reread at once, and a complete reread that also misses it sets it aside as gone. If a deadline moved because a document went, check the docket on regulations.gov.

## Dates that can't be right

A claim with no end date, or one that ends before it starts, is set aside with that reason. A printed time the app couldn't read leaves the claim at the end of its day, marked "A time is printed but was not read". Read the notice, quoted in the "Why this date" panel, and plan against the time it states.

## A failed job

The Sources page lists the 20 newest failed jobs with their arguments and error. Find the failed execution's id with `SolidQueue::FailedExecution.order(:id).last(20)` in `bin/rails console`, then run it again:

```sh
bin/rails runner 'SolidQueue::FailedExecution.find(ID).retry'
```

## Handled without you

- **A crash between storing a body and applying it.** The fetch is `ok` with no Applied time. The body was stored before parsing, and the next read of the same request applies it. Repeated apply lock timeouts mean a long transaction is holding the lock.
- **A notice and its docket that haven't met.** A notice no docket cites is listed under the board as awaiting Regulations.gov, and a docket citing a notice the app hasn't read shows "Awaiting Federal Register". The app looks up missing numbers at 47 minutes past each hour.
- **Duplicates.** A response identical to the last one applied is `unchanged`. A catch-all docket's copy of a document that a specific docket holds joins that docket as a duplicate posting.
- **Old or out-of-order reads.** A read older than what's stored is refused and counted. A response whose every match is older is `regressed`; repeated ones point to a cache between here and the website. A modify time later than the read is cut back to the read time.
- **The two Regulations.gov endpoints disagreeing.** The app reads only the list endpoint; `docs/providers.md` records a case where the detail endpoint differed.

## Pages

- "No dockets yet" means no Regulations.gov read has been applied. Run `bin/jobs` or `bin/demo`.
- "No dockets match these filters" means the filters exclude everything. Clear filters resets them.
- A panel that says "Could not load this docket" links to the docket's own page. A 500 page means an exception, and the log has it.
- Signed out, the token pages and Previous and Next capture send you to `/session/new`. The board, docket pages, Sources and the Change feed stay open.
