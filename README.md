# Docket Clock

Docket Clock exists to answer one question for a regulatory-affairs team: when is the last moment we can file a comment on this CMS or FDA rule, and how sure are we?

## The problem

When a federal agency proposes a rule, the public gets a window to comment. Two government websites publish when that window closes, and they can disagree:

- **The hour.** In a read on November 27, 2026, Federal Register document 2026-21420 printed "no later than 5 p.m. Eastern Standard Time on December 15, 2026." Regulations.gov, where the comments are filed, closed the same period at 11:59:59 p.m. Eastern. Planning against the later time misses the deadline by nearly seven hours.
- **The day.** Regulations.gov stores closing times in UTC, so 11:59:59 p.m. Eastern on December 15 is written as December 16. Reading the date alone lands a day late.
- **Several dates in one docket.** FDA docket FDA-2026-D-11783 held documents closing on November 27 and December 28, an extension whose end date fell before its own start date, and two extension requests with no end date at all.

The two websites are records of one event kept by two agencies, cross-referenced by Federal Register document number. They are not independent measurements.

## Run it

Needs Ruby 4.0.10 and PostgreSQL 17 or newer.

```sh
bin/setup
```

This installs the gems, prepares the database, builds the CSS and starts the app at http://localhost:3000. `bin/setup --skip-server` does the same without starting it.

The board at `/` lists every CMS and FDA docket with the time to plan against in Eastern time, what each website says, and the status in words: Agreed, Hour differs, Conflict, One source, No date or Closed. Tiles count the dockets closing today, the conflicts, the hour differences and the claims set aside. Filters narrow it by agency, status and text, and stay in the URL. Federal Register notices that no Regulations.gov docket cites yet are listed below the table as awaiting Regulations.gov. When a website has had no applied or unchanged read for three hours, an amber banner names it and says its values are as of its last good read; the board keeps showing them, because an old deadline is still the best plan.

Each docket key opens a "Why this date" panel on the board. It gives the plan, the rule that chose it, and every claim behind it: the published wording, how the claim was linked, the rule that set it aside if one did, and the fetch it came from. The same panel heads the docket's own page at `/dockets/:id`, which also lists the docket's events and fetches and works without JavaScript.

The board works from the keyboard. Search filters a moment after you stop typing. The agency and status selects wait for Apply or Enter, so changing a select never reloads the page on its own. A status message announces how many dockets are shown. Enter on a docket opens its panel with focus on the panel's heading, and Esc closes it and returns focus to the docket.

```sh
bin/jobs
```

This starts the background worker. Every hour it reads both agencies' open comment periods, the Federal Register at minute 7 and Regulations.gov at minute 37, records every response, keeping each new body as it arrived before parsing it, and plans every docket's deadline from what both websites say. Regulations.gov needs an [api.data.gov key](https://api.data.gov/signup/) in `REGULATIONS_GOV_API_KEY`. Each run logs one line with its counts.

## Demo

```sh
bin/setup --skip-server
bin/demo
```

`bin/demo` empties the development database, then replays every capture in `spec/fixtures/files/providers` in time order through the same window sync the hourly jobs run, with the clock stopped at each capture's time. It starts the app at http://localhost:3000 with the clock left at the last capture. It makes no live request and starts no job. It refuses to run outside development, or on a database whose name does not end in `_development`. Until `bin/record` has made a capture, there is nothing to replay.

## Test it

```sh
bin/ci
```

This runs, in order: setup, RuboCop, bundler-audit, the importmap audit, Brakeman, the fast specs, the browser specs and the concurrency specs. GitHub Actions runs the same command on every pull request.

- Fast specs: `bundle exec rspec --tag '~type:system' --tag '~concurrency'`
- Browser specs: `bundle exec rspec --tag type:system`. They need Chrome installed and skip with a message without it; GitHub Actions checks for Chrome first, so there they cannot skip. The first run downloads Chrome for Testing 157, which [ADR 0018](docs/adr/0018-versions-and-gems.md) pins.
- Concurrency specs: `bundle exec rspec --tag concurrency`. They prove on two database connections at once that docket events commit in id order, so a reader resuming after an id never misses one. They commit real rows and empty the tables afterwards.

## Record provider responses

The specs never call the Federal Register or Regulations.gov; they use canned responses. `bin/record` saves live responses into `spec/fixtures/files/providers`:

```sh
bin/record
```

It needs an [api.data.gov key](https://api.data.gov/signup/) in `REGULATIONS_GOV_API_KEY` and sends it only in the `X-Api-Key` header. Each run writes one capture: both agencies' open comment periods from both websites, a full read of each Regulations.gov docket they belong to (catch-all dockets excepted), and the Federal Register documents those dockets cite that the first read missed. Every response is stored as returned, with a `.meta.json` sidecar naming its request, and a spec fails if any recording contains a key. If a request raises, or you stop it with Ctrl-C, `bin/record` keeps nothing and asks you to run it again; its last line counts the responses that were not 200.
