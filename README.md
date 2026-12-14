# Docket Clock

[![CI](https://github.com/TyyHunt/docket_clock/actions/workflows/ci.yml/badge.svg)](https://github.com/TyyHunt/docket_clock/actions/workflows/ci.yml)

Docket Clock tells a regulatory-affairs team the last moment they can file a comment on a CMS or FDA rule, and how much to trust that time. It reads the Federal Register and Regulations.gov every hour, works out one deadline per docket in Eastern time, and traces every deadline back to the wording it came from.

## Why

When a federal agency proposes a rule, the public gets a window to comment. Two government websites publish when that window closes, and they don't always agree.

- **The hour.** On November 27, 2026, Federal Register document 2026-21420 said comments were due "no later than 5 p.m. Eastern Standard Time on December 15, 2026." Regulations.gov, where comments are actually filed, had the same period closing at 11:59:59 p.m. Eastern. Going by Regulations.gov would leave you almost seven hours late.
- **The day.** Regulations.gov stores closing times in UTC, so 11:59:59 p.m. Eastern on December 15 is written as December 16. Read only the date and you're a day late.
- **Several dates in one docket.** FDA docket FDA-2026-D-11783 had documents closing on November 27 and December 28, an extension that ended before it started, and two extension requests with no end date.

Both sites record the same comment period and cross-reference it by Federal Register document number, so two matching dates are one record, not two confirmations. When they disagree, Docket Clock plans against the earliest closing time that hasn't passed.

## How it works

```mermaid
flowchart LR
  FR[Federal Register] --> Read
  RG[Regulations.gov] --> Read
  Read["Sources: read and store each response"] --> Apply["Dockets.apply, under one lock"]
  Apply --> Plan["DeadlinePolicy"]
  Plan --> Board["Board and docket pages"]
  Plan --> Feed["Event feed: /api/v1/events"]
  Feed --> Consumer["bin/consumer"]
```

1. Background jobs read both websites on a schedule. Every response body is stored exactly as it arrived before it's parsed, so any result can be traced to its source and applied again after a parser fix.
2. Parsed records go through `Dockets.apply`, the only code that writes claims, dockets and events, inside one PostgreSQL advisory lock. The database itself refuses an older version of a record, so a late or cached read can't roll a deadline back.
3. `DeadlinePolicy` picks each docket's deadline from its claims with twelve named rules and records which rule decided.
4. Every change to a docket's deadline or status writes an event. Event ids are drawn under the same lock, so a client reading the feed from a given id never misses an event.

The code is split into `Sources` (HTTP, parsing and stored responses) and `Dockets` (claims, deadlines and events), and a spec fails the build if `Dockets` reaches into `Sources`. The [design specification](docs/spec.md) and the [decision records](docs/adr/README.md) cover the rest.

## Getting started

You'll need:

- Ruby 4.0.10
- PostgreSQL 17 or newer
- Chrome, only for the browser specs

```sh
bin/setup
```

That installs the gems, prepares the database, builds the CSS and starts the app at http://localhost:3000. Pass `--skip-server` to stop before starting it.

A new database has no dockets. Load some by replaying saved captures with [`bin/demo`](#replay-captures), or by reading both websites live with [`bin/jobs`](#read-live).

The board, docket pages, Sources and the Change feed are open to anyone. To create API tokens or step through captures, sign in at `/session/new` as `demo@example.com` with the password `docket-clock-demo`. That account is seeded only in development and test, and there's no sign-up.

### Replay captures

```sh
bin/setup --skip-server
bin/demo
```

`bin/demo` empties the app's tables in the development database, people and tokens included, along with the consumer's saved state. It then replays every capture in order through the same sync code the jobs use, with the clock set to each capture's time, and starts the app with the clock stopped at the last capture. It prints the demo login and a `bin/consumer` command with a fresh token.

Signed in, Previous capture and Next capture, on the board or a docket's page, move the clock to the neighboring capture and plan every docket again at that time, so you can watch a deadline pass. Only the clock moves; the data from every capture stays loaded.

`bin/demo` never makes a live request or starts the job worker, and it refuses to run outside development or against a database whose name doesn't end in `_development`. It needs at least one capture from [`bin/record`](#record-captures), and with none it stops before changing anything.

### Read live

```sh
bin/jobs
```

The worker reads the Federal Register at 7 minutes past each hour and Regulations.gov at 37 past. At 47 past it looks up, by number, any Federal Register notice a docket cites that the app hasn't read yet. At 3:17 a.m. Eastern it rereads every open docket in full, and it rereads a docket straight away when a document still open drops out of the hourly read. Only a complete read can set a document aside as gone, and a document that comes back is used again.

Regulations.gov needs an [api.data.gov key](https://api.data.gov/signup/) in `REGULATIONS_GOV_API_KEY`. The key is only ever sent in the `X-Api-Key` header. The Federal Register doesn't need one.

### Record captures

```sh
bin/record
```

`bin/record` reads both websites once and saves every response to `spec/fixtures/files/providers` for `bin/demo` to replay, each beside a `.meta.json` file naming its request. If a request fails or you press Ctrl-C, nothing is kept. A spec fails if an API key ever ends up in a recording.

## Using it

### The board

The board at `/` lists every CMS and FDA docket with the deadline to plan against, what each website says, and a status:

| Status | Meaning |
|---|---|
| Agreed | Both websites give the same closing time. |
| Hour differs | Same day, different times. The earlier one is the plan. |
| Conflict | Different days. The earliest one still ahead is the plan. |
| One source | Only one website has a closing time still ahead. |
| No date | There's no usable closing time. |
| Closed | Every closing time has passed. |

Open dockets come first, soonest deadline at the top. Tiles above the table count what closes today, the conflicts, the hour differences and the claims set aside. Filters for agency, status and text are kept in the URL.

If a website hasn't been read successfully for three hours, an amber banner says so. The board keeps showing that website's last values, since an old deadline is still the best one available.

Click a docket's key to open its "Why this date" panel. It names the rule that picked the deadline and lists every claim behind it: the exact wording each website published, how the claim was matched to the docket, why it was set aside if it was, and the stored response it came from. Each docket also has its own page at `/dockets/:id`, which works without JavaScript.

### Accessibility

The board works from the keyboard. Enter opens a docket's panel and moves focus to its heading, and Esc closes it and returns focus to the docket. The agency and status filters wait for Apply or Enter rather than reloading on change. Screen readers hear how many dockets are showing and when stepping between captures moves the clock.

Every color comes from one palette, and a spec checks each text color for 4.5:1 contrast and each border and the focus ring for 3:1. Another spec checks every page for one `h1`, a skip link, captioned tables with scoped headers and a label on every field.

### Sources

`/sources` shows how the reads are going: each website's last good read, the reads of the last 24 hours by status, failed jobs, numbers skipped after repeated failures and the 50 newest fetches. Each fetch has a page with its request, status and the first 4 KB of the stored body. After a parser fix, `bin/rails "sources:reparse[FETCH_ID]"` applies a stored body again.

## API

Requests authenticate with a bearer token in the `Authorization` header. Sign in and create one at `/api_tokens`. The token is shown once, and only its SHA-256 digest is stored.

| Endpoint | Returns |
|---|---|
| `GET /api/v1/events?after=N&limit=M` | Events after id `N` in id order, with `next_after` and `head`. `limit` is 1 to 500, default 100. |
| `GET /api/v1/dockets?agency=&status=&after=&limit=` | Dockets in id order. `limit` is 1 to 200, default 50. |
| `GET /api/v1/dockets/:id` | One docket with every claim's raw value, precision, link method, set-aside reason and source fetch. |

Events follow the schema in [`docs/events/docket.v1.json`](docs/events/docket.v1.json). Once you've read an event id, a smaller one never appears later, but ids can skip after a rollback, so resume from `next_after` rather than the last id plus one.

Errors are `application/problem+json`: 401 for a missing or invalid token, 404, 422 for a bad parameter, and 429 with `Retry-After: 60` once a token passes 120 requests a minute.

### Following the feed

```sh
DOCKET_CLOCK_TOKEN=<token> bin/consumer
```

[`bin/consumer`](contrib/consumer/consumer.rb) is a feed client written with only Ruby's standard library. It keeps its own copy of each docket, applies an event only when its id is higher than the one that copy holds, and saves its state and cursor atomically after each page. Stop it at any point and it resumes where it left off; replaying from 0 changes nothing. `DOCKET_CLOCK_URL` (default http://localhost:3000) and `DOCKET_CLOCK_STATE` point it elsewhere.

## Tests

```sh
bin/ci
```

`bin/ci` runs RuboCop, bundler-audit, the importmap audit and Brakeman, then the fast, browser and concurrency specs. GitHub Actions runs it on every pull request and every push to `main`. No spec calls the Federal Register or Regulations.gov.

| Group | Command | Notes |
|---|---|---|
| Fast | `bundle exec rspec --tag '~type:system' --tag '~concurrency'` | |
| Browser | `bundle exec rspec --tag type:system` | Downloads Chrome for Testing 157 on first run; skips if Chrome is missing, except in CI. |
| Concurrency | `bundle exec rspec --tag concurrency` | Two database connections prove events commit in id order. |

`spec/golden_spec.rb` replays every capture, compares the top 10 dockets on the board with `spec/golden/dockets.yml` and checks two dockets whose plans were worked out by hand from the raw responses. `UPDATE_GOLDEN=1` rewrites that file.

## Limits

- It runs locally; there's no hosted version and no real users yet.
- It reads two agencies, CMS and FDA. [docs/scaling.md](docs/scaling.md) covers what would change at 10 and 100.
- It shows the safest time to plan against, not legal advice. The agency's own notice governs.
- The ordering and redelivery guarantees are tested with one worker, one feed and one consumer, not proven in production.
- The performance notes still use synthetic data.
- A Federal Register notice is kept only if its agency list carries the CMS or FDA slug. In the first capture, 2026-23237 names CMS without a slug, so CMS-2026-4159 reads "One source" instead of "Agreed", with the same planned time.

## Documentation

- [Explainer](docs/explainer.md): a plain-English overview for a regulatory-affairs lead
- [Design specification](docs/spec.md): data model, deadline rules, events, screens and failure handling
- [Decision records](docs/adr/README.md): 22 decisions and the alternatives each one rejected
- [Providers](docs/providers.md): how both APIs behave and the problems the app handles
- [Runbook](docs/runbook.md): what each failure looks like and what to do about it
- [Scaling](docs/scaling.md) and [Performance](docs/performance.md): the request budget, growth limits and query plans

## Built with

Ruby on Rails 8.1 and PostgreSQL, with Solid Queue and Solid Cache in the same database; Turbo, Stimulus and Tailwind CSS; RSpec, Capybara and Selenium.

## How it was built

I designed and built Docket Clock over a week starting in late November 2026. Several AI models reviewed the design independently, and each decision record in `docs/adr/` names the alternatives I rejected. An AI coding assistant wrote code from the specs and decisions I set, and every change landed through a pull request with CI. Where its suggestions didn't fit, I overruled them. It proposed writing the README only before the repository went public, for one; I had the README grow with each pull request instead.

## License

Docket Clock is released under the [MIT License](LICENSE).
