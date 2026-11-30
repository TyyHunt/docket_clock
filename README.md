# Docket Clock

**When is the last moment we can file a comment on this CMS or FDA rule, and how sure are we?**

Docket Clock answers that for a regulatory-affairs team. It reads the Federal Register and Regulations.gov every hour, plans one deadline per docket in Eastern time, and shows the published wording and the rule behind every plan.

[Why](#why) · [Features](#features) · [Quick start](#quick-start) · [Using the app](#using-the-app) · [Getting data](#getting-data) · [API](#api) · [Testing](#testing) · [Documentation](#documentation)

## Why

When a federal agency proposes a rule, the public gets a window to comment. Two government websites publish when that window closes, and they can disagree:

- **The hour.** In a read on November 27, 2026, Federal Register document 2026-21420 printed "no later than 5 p.m. Eastern Standard Time on December 15, 2026." Regulations.gov, where the comments are filed, closed the same period at 11:59:59 p.m. Eastern. Planning against the later time misses the deadline by nearly seven hours.
- **The day.** Regulations.gov stores closing times in UTC, so 11:59:59 p.m. Eastern on December 15 is written as December 16. Reading the date alone lands a day late.
- **Several dates in one docket.** FDA docket FDA-2026-D-11783 held documents closing on November 27 and December 28, an extension whose end date fell before its own start date, and two extension requests with no end date at all.

The two websites are records of one event kept by two agencies, cross-referenced by Federal Register document number. They are not independent measurements. Docket Clock plans against the earliest closing time still ahead, because filing early is always safe and filing late is not.

## Features

- **One deadline per docket.** Every closing time is read into Eastern time with its exact wording. A record that cannot be right, such as one with no end date or one that ends before it starts, is set aside with the reason.
- **A status in words.** Each docket reads Agreed, Hour differs, Conflict, One source, No date or Closed.
- **Why this date.** A panel shows the plan, the rule that chose it, and every claim behind it.
- **Freshness warnings.** A banner names a website that has gone quiet, and the board keeps its last good values.
- **Every response kept.** Each new response body is stored as it arrived, before it is parsed.
- **A change feed.** Programs follow an ordered JSON feed of docket events with a bearer token.
- **Keyboard first.** The board, its filters and the panel all work without a mouse.

## Quick start

Docket Clock runs on your machine; there is no hosted version. You need Ruby 4.0.10 and PostgreSQL 17 or newer.

```sh
bin/setup
```

This installs the gems, prepares the database, builds the CSS and starts the app at http://localhost:3000. `bin/setup --skip-server` does the same without starting it.

The board and docket pages need no sign-in. To create API tokens, sign in at `/session/new` as the seeded user:

| Email | Password |
|---|---|
| demo@example.com | docket-clock-demo |

The seed runs only in development and test. There is no sign-up.

A new database has no dockets. To fill it, replay saved captures with [`bin/demo`](#replay-the-demo), or read both websites live with [`bin/jobs`](#hourly-sync).

## Using the app

### The board

`/` lists every CMS and FDA docket with the time to plan against in Eastern time, what each website says, and its status:

| Status | Meaning |
|---|---|
| Agreed | Both websites give the same closing time |
| Hour differs | Same day, different hours; the earlier hour is the plan |
| Conflict | Different days; the earliest time still ahead is the plan |
| One source | Every closing time still ahead comes from one website |
| No date | No usable closing time |
| Closed | Every closing time has passed |

Open dockets come first, soonest first, then those with no date, then closed ones. Tiles count the dockets whose plan is still ahead today, the conflicts, the hour differences and the claims set aside.

Filters narrow the list by agency, status and text, and stay in the URL. An agency or status the board does not offer is ignored.

Federal Register notices that no Regulations.gov docket cites yet are listed below the table as awaiting Regulations.gov.

When a website has had no applied or unchanged read for three hours, an amber banner names it and says its values are as of its last good read. The board keeps showing them, because an old deadline is still the best plan.

### Why this date

Each docket key opens a "Why this date" panel on the board. It gives the plan, the rule that chose it, and every claim behind it: the published wording, how the claim was linked, the rule that set it aside if one did, and the fetch it came from.

The same panel heads the docket's own page at `/dockets/:id`, which also lists the docket's events and fetches and works without JavaScript.

### Keyboard

- Search filters a moment after you stop typing.
- The agency and status selects wait for Apply or Enter, so changing a select never reloads the page on its own.
- A status message announces how many dockets are shown.
- Enter on a docket opens its panel with focus on the panel's heading.
- Esc closes the panel and returns focus to the docket, unless focus is in a form field.
- If a docket cannot be loaded, the panel says so as an alert.

### API tokens

Signed in, `/api_tokens` creates a named token for a program and shows it once, on a page sent with `Cache-Control: no-store`. It lists your tokens with when each was last used, and revokes one with a button. Only a SHA-256 digest of each token is stored.

### Change feed

`/events` lists the last 100 events, newest first, with the head. Signed in, it also shows each of your active tokens' acknowledged cursor and its lag: the head minus that cursor.

## Getting data

| Command | What it does | Live requests |
|---|---|---|
| `bin/jobs` | Reads both websites every hour | Yes |
| `bin/record` | Saves one capture of both websites for the specs and the demo | Yes |
| `bin/demo` | Replays saved captures | No |

The Federal Register needs no key. Regulations.gov needs an [api.data.gov key](https://api.data.gov/signup/) in `REGULATIONS_GOV_API_KEY`, sent only in the `X-Api-Key` header.

### Hourly sync

```sh
bin/jobs
```

This starts the background worker. Every hour it reads both agencies' open comment periods, the Federal Register at minute 7 and Regulations.gov at minute 37. It records every response, keeping each new body as it arrived before parsing it, then plans every docket's deadline from what both websites say. Each run logs one line with its counts.

### Record a capture

```sh
bin/record
```

This writes one capture to `spec/fixtures/files/providers`:

- both agencies' open comment periods from both websites;
- a full read of each Regulations.gov docket they belong to, catch-all dockets excepted;
- the Federal Register documents those dockets cite that the first read missed.

Every response is stored as returned, with a `.meta.json` sidecar naming its request, and a spec fails if any recording contains a key. If a request raises, or you stop it with Ctrl-C or by closing the terminal, `bin/record` keeps nothing and asks you to run it again. Its last line counts the responses that were not 200.

### Replay the demo

```sh
bin/setup --skip-server
bin/demo
```

`bin/demo` empties the development database's tables, people and tokens included, and the consumer's saved state. It replays every capture in time order through the same window sync the hourly jobs run, with the clock stopped at each capture's time. Then it starts the app at http://localhost:3000 with the clock left at the last capture, and prints the demo login and a `bin/consumer` command with a fresh token.

- A capture that lacks a request is reported, and the replay goes on.
- It makes no live request and starts no job, even with `SOLID_QUEUE_IN_PUMA` set.
- It refuses to run outside development, or on a database whose name does not end in `_development`.
- Until `bin/record` has made a capture, there is nothing to replay.

## API

Send a token from `/api_tokens` in an `Authorization: Bearer <token>` header.

| Endpoint | Returns |
|---|---|
| `GET /api/v1/events?after=N&limit=M` | The docket events after id `N`, in id order, with `next_after` to send next time and the `head` it read up to. `limit` is 1 to 500, default 100. |
| `GET /api/v1/dockets?agency=&status=&after=&limit=` | Dockets by id. `limit` is 1 to 200, default 50. |
| `GET /api/v1/dockets/:id` | One docket with every link's raw value, precision, link method, set-aside reason and fetch. |

Each event matches the schema in [`docs/events/docket.v1.json`](docs/events/docket.v1.json).

The `after` a token sends, at most the head, is kept as its acknowledged cursor. An event id is drawn only under the apply lock, so once a reader has seen an id, no smaller one commits later. Ids can still skip after a rollback, so always send `next_after`, never `last + 1`.

### Errors

- A blank parameter counts as absent.
- Errors are `application/problem+json`: 401 with `WWW-Authenticate: Bearer realm="api"`, 404, 422 for a bad parameter, and 429 with `Retry-After: 60`.
- The 429 comes past 120 requests a minute per token, counted across all its endpoints.
- A query string Rails cannot parse, or an unexpected error, gets Rails' standard error response instead.

### Follow the feed

```sh
DOCKET_CLOCK_TOKEN=<token> bin/consumer
```

[`bin/consumer`](contrib/consumer/consumer.rb) is standalone Ruby using only the standard library. It reads `/api/v1/events` after its saved cursor and applies an event to its copy of a docket only when the event's id is newer than the one it holds. It prints one line per event it applies, then writes its copy and cursor together to `tmp/consumer/state.json`, through a temporary file and a rename, before it asks for more.

- Stopped at any point, it resumes from its saved cursor and reaches the same state. Replaying from 0 changes nothing.
- It waits as long as `Retry-After` asks after a 429, and backs off up to 60 seconds while the app is unreachable.
- It stops if the app refuses its token or redirects it.
- `DOCKET_CLOCK_URL` (default http://localhost:3000) and `DOCKET_CLOCK_STATE` change where it reads and writes.

## Testing

```sh
bin/ci
```

This runs, in order: setup, RuboCop, bundler-audit, the importmap audit, Brakeman, the fast specs, the browser specs and the concurrency specs. GitHub Actions runs the same command on every pull request and every push to `main`.

The specs never call the Federal Register or Regulations.gov; they use canned responses.

| Suite | Command |
|---|---|
| Fast | `bundle exec rspec --tag '~type:system' --tag '~concurrency'` |
| Browser | `bundle exec rspec --tag type:system` |
| Concurrency | `bundle exec rspec --tag concurrency` |

- **Browser specs** need Chrome installed and skip with a message without it. GitHub Actions checks for Chrome first, so there they cannot skip. The first run downloads Chrome for Testing 157, which [ADR 0018](docs/adr/0018-versions-and-gems.md) pins.
- **Concurrency specs** prove on two database connections at once that docket events commit in id order, so a reader resuming after an id never misses one. They commit real rows and empty the tables afterwards.

## Documentation

- [Explainer](docs/explainer.md): the app for a regulatory-affairs lead, without code.
- [Design specification](docs/spec.md): the data model, the deadline rules, events, screens and failure states.
- [Decision records](docs/adr/README.md): 22 architecture decisions, each with the alternatives it rejected.
- [Providers](docs/providers.md): both websites' APIs, the requests the app makes and the problems each one has.

## Built with

- Ruby on Rails 8.1 and PostgreSQL, with Solid Queue and Solid Cache in the same database
- Turbo and Stimulus through importmap, and Tailwind CSS
- RSpec, Capybara and Selenium with Chrome for Testing

## License

Docket Clock is released under the [MIT License](LICENSE).
