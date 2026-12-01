# Docket Clock

Docket Clock tells a regulatory-affairs team the last moment they can file a comment on a CMS or FDA rule, and how much to trust that time. It checks the Federal Register and Regulations.gov every hour and works out one deadline per docket in Eastern time. Every deadline traces back to the wording it came from.

## Why

When a federal agency proposes a rule, the public gets a window to comment. Two government websites publish when that window closes, and they don't always agree.

- **The hour.** On November 27, 2026, Federal Register document 2026-21420 said comments were due "no later than 5 p.m. Eastern Standard Time on December 15, 2026." Regulations.gov, where comments are actually filed, had the same period closing at 11:59:59 p.m. Eastern. Going by Regulations.gov would leave you almost seven hours late.
- **The day.** Regulations.gov stores closing times in UTC, so 11:59:59 p.m. Eastern on December 15 is written as December 16. Read only the date and you're a day late.
- **Several dates in one docket.** FDA docket FDA-2026-D-11783 had documents closing on November 27 and December 28, an extension that ended before it started, and two extension requests with no end date.

Both sites record the same comment period and are cross-referenced by Federal Register document number, so they aren't two independent sources. When they disagree, Docket Clock plans against the earliest closing time that hasn't passed.

## Getting started

You'll need Ruby 4.0.10 and PostgreSQL 17 or newer. Docket Clock runs locally; there's no hosted version.

```sh
bin/setup
```

That installs the gems, sets up the database, builds the CSS and starts the app at http://localhost:3000. Pass `--skip-server` to set up without starting it.

A new database has no dockets. Load some by replaying saved captures with [`bin/demo`](#demo), or by reading both websites live with [`bin/jobs`](#hourly-sync).

The board and docket pages are open to anyone. To create API tokens, sign in at `/session/new` as `demo@example.com` with the password `docket-clock-demo`. That account is only seeded in development and test, and there's no sign-up.

## Loading data

### Demo

```sh
bin/setup --skip-server
bin/demo
```

`bin/demo` empties the app's tables in the development database, people and tokens included, along with the consumer's saved state. Then it replays every capture in order through the same sync code the hourly jobs use, with the clock set to each capture's time. That includes the docket rereads and the lookups by number each capture recorded. When it's done, it starts the app with the clock left at the last capture and prints the demo login and a `bin/consumer` command with a fresh token.

The board shows the stopped clock and which capture it's on. Signed in, Previous capture and Next capture move the clock to the capture before or after and plan every docket again at that time, so you can watch a deadline pass. Only the clock moves; the data from every capture stays loaded. The board refreshes in place and keeps its filters and scroll position.

It never makes a live request or starts the job worker, and it won't run outside development or against a database whose name doesn't end in `_development`. If a capture is missing a request, it prints which one and carries on. You'll need at least one capture from [`bin/record`](#recording-captures) first.

### Hourly sync

```sh
bin/jobs
```

The worker reads the Federal Register at 7 minutes past each hour and Regulations.gov at 37 past. At 47 past it asks the Federal Register, by number, for any notice a docket cites that it doesn't have yet, 20 numbers at a time. At 3:17 a.m. Eastern it rereads every open docket in full. It saves each new response body exactly as it arrived before parsing it, then recalculates every docket's deadline, closing any whose deadline has passed. Each run logs a one-line summary.

When a document still open drops out of a complete read of the window, its docket is reread straight away. If that full read misses it too, the document is set aside as gone, and it comes back as soon as a read finds it again. A read with a failed page, or one that stops at its 20th page, proves nothing, so it never marks a document gone. A number the Federal Register fails to return 3 times running is skipped for 24 hours.

Catch-all dockets such as CMS_FRDOC_0001 repeat documents that belong elsewhere. When a specific docket holds the same Federal Register number, the copy joins that docket, set aside as a duplicate posting, and the catch-all docket made for it is retired into the specific one.

Regulations.gov needs an [api.data.gov key](https://api.data.gov/signup/) in `REGULATIONS_GOV_API_KEY`. The key is only ever sent in the `X-Api-Key` header. The Federal Register doesn't need one.

### Recording captures

```sh
bin/record
```

`bin/record` reads both websites once and saves the responses to `spec/fixtures/files/providers` for `bin/demo` to replay. A capture holds both agencies' open comment periods from both sites, each Regulations.gov docket they belong to (except catch-all dockets), and any Federal Register documents those dockets cite that the first read missed. It uses the same API key as `bin/jobs`.

Each response is saved as it came back, next to a `.meta.json` file naming the request, and a spec fails if a key ever ends up in a recording. If a request errors, or you stop it with Ctrl-C, nothing is kept and you can run it again. The last line says how many responses weren't 200.

## The board

The board at `/` lists every CMS and FDA docket with the deadline to plan against, what each website says, and a status:

| Status | Meaning |
|---|---|
| Agreed | Both websites give the same closing time. |
| Hour differs | Same day, different times. The earlier one is the plan. |
| Conflict | Different days. The earliest one still ahead is the plan. |
| One source | Only one website has a closing time still ahead. |
| No date | There's no usable closing time. |
| Closed | Every closing time has passed. |

Open dockets come first, soonest deadline at the top, then dockets with no date, then closed ones. Above the table, tiles count what's closing today, the conflicts, the hour differences and the claims set aside. You can filter by agency, status or text, and the filters are kept in the URL.

Federal Register notices that no Regulations.gov docket cites yet are listed under the table, awaiting Regulations.gov. A docket that cites a Federal Register notice the app hasn't read yet shows "Awaiting Federal Register" and the number in that column.

If a website hasn't been read successfully for three hours, an amber banner says so and gives the time of its last good read. The board keeps showing that website's last values, since an old deadline is still the best one available.

### Why this date

Click a docket's key to open its "Why this date" panel. It names the rule that picked the deadline and lists every claim behind it: the exact wording each website published, how the claim was matched to the docket, why it was set aside if it was, and which fetch it came from.

Each docket also has its own page at `/dockets/:id`. It shows the same panel plus the docket's events and fetches, and it works without JavaScript.

### Keyboard

The board works from the keyboard. Search updates shortly after you stop typing. The agency and status dropdowns wait for Apply or Enter, so changing one never reloads the page by itself. Enter opens a docket's panel and moves focus to its heading. Esc closes it and puts focus back on the docket, unless you're typing in a form field. Screen readers hear how many dockets are showing, and if a docket fails to load the panel announces it.

Every page starts with a Skip to content link, and anything focused from the keyboard gets the same 3 px blue outline. Colours come from one palette, the `@theme` block in `app/assets/tailwind/application.css`. A spec checks that every text colour reaches 4.5:1 and every border and the focus ring 3:1 against the colour behind it, and that no view uses a colour outside the palette. Another checks that each page has one `h1`, captioned tables with scoped headers, and a label on every field.

## Sources

`/sources` shows how the reads are going: each website's last good read and when it was last rate limited, the reads in the last 24 hours counted by status, the newest failed jobs with their errors, and the 50 newest fetches. Each fetch has its own page with its request, status and record counts and the first 4 KB of the body it stored. The docket page and the "Why this date" panel link to the fetch behind each claim. Federal Register numbers skipped after failing 3 times running are listed too.

After a parser fix, `bin/rails "sources:reparse[FETCH_ID]"` applies a kept body again as a new fetch that names the old one and keeps its read time, so a newer read still wins.

## API

Programs authenticate with a bearer token in the `Authorization` header. Sign in and go to `/api_tokens` to create one. The token is shown once, on a page browsers aren't allowed to cache, and only its SHA-256 digest is stored. The same page shows when each token was last used and lets you revoke it.

| Endpoint | Returns |
|---|---|
| `GET /api/v1/events?after=N&limit=M` | Events after id `N` in id order, with `next_after` and `head`. `limit` is 1 to 500, default 100. |
| `GET /api/v1/dockets?agency=&status=&after=&limit=` | Dockets in id order. `limit` is 1 to 200, default 50. |
| `GET /api/v1/dockets/:id` | One docket, with each claim's raw value, precision, how it was linked, why it was set aside and the fetch it came from. |

Events follow the schema in [`docs/events/docket.v1.json`](docs/events/docket.v1.json). Event ids are assigned under a database lock, so once you've read an id, a smaller one never shows up later. Ids can skip after a rollback, though, so ask for `next_after` rather than the last id plus one.

Each token's last `after`, capped at the head, is saved as its cursor. `/events` lists the 100 newest events, and when you're signed in it also shows how far each of your tokens is behind the head.

Errors use `application/problem+json`: 401 when the token is missing or not valid, 404, 422 for a bad parameter, and 429 with `Retry-After: 60` once a token passes 120 requests a minute across all endpoints. Blank parameters count as missing. A query string Rails can't parse, or an unexpected server error, gets Rails' default error response instead.

### Following the feed

```sh
DOCKET_CLOCK_TOKEN=<token> bin/consumer
```

[`bin/consumer`](contrib/consumer/consumer.rb) is a small feed client that uses only Ruby's standard library. It keeps its own copy of each docket and applies an event only when its id is higher than the one the copy holds, printing a line for each one it applies. After each page it saves its copies and cursor to `tmp/consumer/state.json` through a temporary file and a rename, so you can stop it at any point and it resumes where it left off. Replaying from 0 changes nothing.

It waits as long as `Retry-After` asks, backs off for up to a minute while the app is unreachable, and exits if its token is refused or the app redirects it. `DOCKET_CLOCK_URL` (default http://localhost:3000) and `DOCKET_CLOCK_STATE` point it somewhere else.

## Tests

```sh
bin/ci
```

`bin/ci` runs RuboCop, bundler-audit, the importmap audit and Brakeman, then the fast, browser and concurrency specs. GitHub Actions runs it on every pull request and every push to `main`. The specs never call the Federal Register or Regulations.gov; they use canned responses.

You can also run each group of specs on its own:

- Fast: `bundle exec rspec --tag '~type:system' --tag '~concurrency'`
- Browser: `bundle exec rspec --tag type:system`. These need Chrome and skip with a message if it's missing, except on GitHub Actions, which checks for Chrome first. The first run downloads Chrome for Testing 157, pinned in [ADR 0018](docs/adr/0018-versions-and-gems.md).
- Concurrency: `bundle exec rspec --tag concurrency`. These use two database connections at once to prove that events commit in id order, so a reader resuming after an id never misses one. They write real rows and empty the tables afterwards.

Once `bin/record` has made a capture, `spec/golden_spec.rb` replays every capture and compares the first 10 dockets on the board with `spec/golden/dockets.yml`. `UPDATE_GOLDEN=1` rewrites that file. Until then the spec, and the checks on recordings, are skipped.

## Limits

- It runs on your machine. There's no hosted version, and it has had no users yet.
- It reads two agencies, CMS and FDA, a few hundred records in all. Nothing has run at a larger scale; [docs/scaling.md](docs/scaling.md) says what would change.
- It shows the safest time to plan against, but it isn't legal advice. The agency's own notice governs.
- It has one worker, one feed and one consumer. The ordering and redelivery guarantees are argued and tested here, not proven in production.
- Until `bin/record` makes the first capture, the specs run on canned responses, the golden-file check is skipped and the performance notes use synthetic data.

## Documentation

- [Explainer](docs/explainer.md): a plain-English overview for a regulatory-affairs lead.
- [Runbook](docs/runbook.md): what each failure looks like, what the app already did, and what's left to do.
- [Scaling](docs/scaling.md): the request budget, and what changes at 10 and 100 agencies.
- [Performance](docs/performance.md): query plans and times, and how to measure them again.
- [Design specification](docs/spec.md): the data model, deadline rules, events, screens and failure handling.
- [Decision records](docs/adr/README.md): 22 architecture decisions and the alternatives each one rejected.
- [Providers](docs/providers.md): how both APIs behave and the problems the app has to handle.

## Built with

- Ruby on Rails 8.1 and PostgreSQL, with Solid Queue and Solid Cache in the same database
- Turbo and Stimulus through importmap, and Tailwind CSS
- RSpec, Capybara and Selenium with Chrome for Testing

## How it was built

I designed and built Docket Clock over a week starting in late November 2026 with AI help. Several AI models reviewed the design independently; each decision record in `docs/adr/` names the alternatives it rejected. An AI coding assistant wrote code from specs and decisions I set, and every change landed through a pull request with CI. I turned down its suggestions where they didn't fit: it proposed writing the README only before the repository went public, and I had it grow with each pull request instead.

## License

Docket Clock is released under the [MIT License](LICENSE).
