# Runbook

What each failure looks like in Docket Clock, what the app has already done about it, and what's left for you to do. The Sources page at `/sources` is the place to start for anything to do with reads: it shows each website's last good read, the reads of the last 24 hours by status, failed jobs and the newest fetches, each with its own page.

## Reads

### A website is down or times out

You see `failed` fetches on the Sources page, and after three hours without a good read, an amber banner on the board naming the website.

The app recorded each failed request with its error and went on to the next agency. A failed window read makes the job raise, and Solid Queue runs it up to 3 times in all, further apart each time; after that the next hourly run tries again. The board keeps the last good values, marked "as of" that read.

To do: nothing, unless it lasts. If it does, open a failed fetch to read the error, and check the website itself. A failed docket reread or lookup by number does not raise; it waits for its next run.

### Rate limited

You see a `rate_limited` fetch and "Last rate limited" on the Sources page.

The app stopped that run at the 429 and doesn't retry inside the hour. Regulations.gov allows 1,000 requests an hour per api.data.gov key.

To do: check that `REGULATIONS_GOV_API_KEY` holds a registered key, not `DEMO_KEY`, and look for something making extra requests with the same key.

### A body the parser refuses

You see a `malformed` fetch. Nothing from it was applied, and the board keeps its last good data.

The body is kept exactly as it arrived.

To do: open the fetch page to read the start of the body, fix the parser, then apply the kept body again:

```sh
bin/rails "sources:reparse[FETCH_ID]"
```

That writes a new fetch naming the old one and keeping its read time, so a newer read still wins.

### The app stopped between storing a body and applying it

You see an `ok` fetch with no "Applied" time.

Its body was stored before parsing, so nothing was lost. The next read of the same request applies it, because a body only counts as unchanged once it has been applied.

To do: nothing. If apply lock timeouts repeat, look for a long transaction holding the lock.

### A Federal Register notice and its docket haven't met yet

A notice no Regulations.gov docket cites is listed under the board as awaiting Regulations.gov. A docket that cites a notice the app hasn't read shows "Awaiting Federal Register" and the number.

The app looks up missing numbers at 47 minutes past each hour, 20 at a time, and retries a failed batch one number at a time.

To do: nothing. A notice joins its docket on the first read that links them.

### A number that keeps failing

The Sources page lists Federal Register numbers skipped for 24 hours after failing 3 times running.

To do: look the number up on federalregister.gov. If it doesn't exist there, the docket cites it wrongly and nothing will fix it from this side; otherwise the app tries again after 24 hours.

### Duplicates and corrections

A response identical to the last one applied is `unchanged` and applies nothing. A catch-all docket's copy of a document that a specific docket holds joins that docket, set aside as a duplicate posting. A newer version of a document replaces the old claim, and a moved deadline writes `docket.deadline_changed` with both times.

To do: nothing.

### Old or out-of-order reads

A read older than what's stored is refused and counted on its fetch. A response in which every stored match is older is marked `regressed` and applies nothing. A modify time later than the read itself is cut back to the read time.

To do: nothing. Repeated `regressed` fetches mean a cache somewhere between here and the website.

### A document that disappears

When a document still open drops out of a complete window read, its docket is reread at once, and every open docket is reread at 3:17 a.m. Eastern. A complete reread that also misses it sets it aside as gone, and the docket plans without it. A read with a failed page never marks anything gone, and a document that comes back is used again.

To do: if a deadline moved because a document went, check the docket on regulations.gov.

### Dates that can't be right

A claim with no end date, or one that ends before it starts, is set aside with that reason. A printed time the app couldn't read leaves the claim at the end of its day, marked "A time is printed but was not read".

To do: read the printed notice, which is quoted in the "Why this date" panel, and plan against the time it states.

### The two Regulations.gov endpoints disagree

The app reads only the list endpoint. `docs/providers.md` records a case where the detail endpoint said otherwise.

To do: nothing in the app; check the docket by hand if it matters.

## Pages

### The board is empty

"No dockets yet" means no Regulations.gov read has been applied: run `bin/jobs` or `bin/demo`. "No dockets match these filters" means the filters exclude everything; Clear filters resets them.

### An error page or a panel that won't load

The panel says "Could not load this docket" with a link to the docket's own page. A 500 page means an exception: the log has it.

### Sent to sign in

Signed out, the token pages and Previous and Next capture send you to `/session/new`. The board, docket pages, Sources and the Change feed stay open.

## Jobs

### A failed job

The Sources page lists the 20 newest failed jobs with their arguments and error. To run one again:

```sh
bin/rails runner 'SolidQueue::FailedExecution.find(ID).retry'
```

`ID` is the failed execution's id, from `SolidQueue::FailedExecution.order(:id).last(20)` in `bin/rails console`.
