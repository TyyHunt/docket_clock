# Docket Clock: design specification

Status: accepted 2026-11-28. Every decision below has an ADR in `docs/adr/`.

## 1. The app

Docket Clock reads the comment deadlines that the Federal Register and Regulations.gov publish for open CMS and FDA dockets, reconciles them into one instant per docket to plan against, and shows every claim and rule behind it. A regulatory-affairs lead at a healthcare company works the board; an integrations engineer pulls the ordered JSON change feed.

For a non-engineer: two government websites can give different closing times for the same public comment period, and this app shows the safe one to plan against and why.

## 2. Scope

**In:** CMS and FDA (`config/agencies.yml`); read-only hourly window reads, a nightly docket sweep and Federal Register backfill by number; `DeadlinePolicy`; an append-only events table, a pull feed and a standalone consumer; the board, docket page and "Why this date" panel, Sources, Change feed, sign-in and API tokens; an offline demo from Ty's recordings.

**Out:** comment text and commenters (never fetched), fuzzy title or RIN matching, push webhooks, other agencies, email, sign-up (seeds create a demo user), hosting, legal advice.

Adding an agency is one line in `config/agencies.yml` plus two recordings.

## 3. Providers

Full detail, sources and the problem list with fixture slots: `docs/providers.md`.

- **Federal Register API v1.** No key. Window: `GET /api/v1/documents.json?conditions[agencies][]=<slug>&conditions[comment_date][gte]=<today Eastern>&per_page=100`. Backfill: `GET /api/v1/documents/{n1,n2}.json`. Both name their fields with `fields[]` (document_number, title, type, agencies, publication_date, comments_close_on, dates, html_url), so a response holds what the parser reads whatever the defaults are (FR2). Hourly at minute 7. The hour of a deadline sits only in the `dates` prose.
- **Regulations.gov API v4.** api.data.gov key in `X-Api-Key`, 1,000 requests an hour. Window: `GET /v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=<today Eastern>&page[size]=250&page[number]=N`. Sweep: `filter[docketId]=<id>`. Hourly at minute 37; sweep 03:17 Eastern. `commentEndDate` is UTC.
- The two are records of one event kept by two agencies, cross-referenced by Federal Register document number. They are not independent measurements, and the README says so.

## 4. Architecture

Two contexts as namespaced models (ADR 0001):

- `Sources` (`app/models/sources/`): `Transport` (live `Net::HTTP`; replay from recordings), `Requests` (every request key), `Recorder`, `Sync`, one parser per provider, `PrintedHour`, `Fetch`. Facade: `Sources.sync(source, mode)`.
- `Dockets` (`app/models/dockets/`): `Claim`, `Docket`, `DocketClaim`, `Event`, `ClaimData` (`Data.define`), `DeadlinePolicy`, `Apply`, `Clock`. Facades: `Dockets.apply(fetch, claim_data)`; under the apply lock, `Dockets.replan` (every docket that is not retired, at `Clock.now`), `Dockets.close_passed`, `Dockets.sweep_done(docket, seen)` and `Dockets.window_done(seen)`; and `Dockets.missing_fr_numbers`, `Dockets.sweepable`, `Dockets.board(filters)`.

`Sources` builds `ClaimData` and calls `Dockets.apply` with them and the fetch row they came from. `Dockets` never parses a payload, builds a URL or names a `Sources` constant, and touches the fetch row only to record the apply on it. `spec/boundary_spec.rb` fails on `Net::HTTP` or `JSON.parse` outside `app/models/sources`, on `Sources::` in any other model, and on `pg_advisory` or an `Event` write outside `app/models/dockets/apply.rb`.

Processes:

| Process | Command | Role |
|---|---|---|
| Web | `bin/rails server` (Puma) | UI and `/api/v1` |
| Jobs | `bin/jobs` (Solid Queue) | `SyncJob` and recurring tasks |
| Database | PostgreSQL 18 | the only shared state, including the queue (ADR 0021) |
| Consumer | `bin/consumer` | standard-library Ruby, HTTP only, its own state file |

```
Federal Register API      Regulations.gov API
          \                    /
     Sources::Transport (live | replay)
          |  fetches (append-only bytes, before parsing)
     parsers -> ClaimData values
          |
     Dockets.apply  [one transaction, advisory lock 2664015410]
       claims (version-pair guard) -> docket_claims -> DeadlinePolicy -> dockets -> events
          |
     GET /api/v1/events?after=N  --->  bin/consumer (cursor + state, atomic rename)
          |
     Board / Docket page / Sources / Change feed (Turbo Frames, morph, Stimulus)
```

## 5. Data model

All times `timestamptz`; ids `bigint`; schema in `db/structure.sql` (ADR 0020). `spec/db/constraints_spec.rb` has one example per CHECK, UNIQUE, foreign key and trigger, each expecting PostgreSQL to refuse a violating row.

**fetches** (ADR 0002)
- `source` NOT NULL CHECK IN (`federal_register`, `regulations_gov`); `request_key` NOT NULL (the request with any key removed); `mode` CHECK IN (`window`, `sweep`, `backfill`).
- `status` NOT NULL CHECK IN (`ok`, `unchanged`, `failed`, `rate_limited`, `malformed`, `regressed`); `http_status`; `error`.
- `body` bytea; `body_sha256` char(64); CHECK (`body` IS NULL OR `body_sha256` = encode(sha256(`body`), 'hex')); CHECK ((`status` IN (`ok`, `malformed`, `regressed`)) = (`body` IS NOT NULL)).
- `records_seen`, `records_applied`, `records_unchanged`, `records_refused` integer default 0; `rate_remaining` (from `X-RateLimit-Remaining`).
- `applied_at`, CHECK (`applied_at` IS NULL OR `status` = 'ok'); `replayed_from_id` references fetches; `fetched_at` NOT NULL.
- Partial index (`source`, `request_key`, `fetched_at` DESC) WHERE `body_sha256` IS NOT NULL.
- Trigger: DELETE raises. UPDATE raises if `body`, `body_sha256`, `source`, `request_key`, `mode` or `fetched_at` IS DISTINCT FROM the old value; if `status` changes other than from `ok` to `malformed` or `regressed`; or if `applied_at` changes once set.

**claims** (one provider document; ADRs 0003, 0004, 0007)
- `source`, `source_id`, UNIQUE (`source`, `source_id`).
- `agency`, `rg_docket_id`, `fr_document_number` (its own number, or `frDocNum`), `title`, `document_type`, `subtype`.
- `starts_at`; `closes_at`; `closes_precision` CHECK IN (`instant`, `day`); CHECK ((`closes_at` IS NULL) = (`closes_precision` IS NULL)); CHECK (`closes_precision` IS DISTINCT FROM 'day' OR (`closes_at` AT TIME ZONE 'America/New_York')::time = TIME '23:59:59').
- `closes_raw` text (the verbatim value and any printed sentence); `closes_note` CHECK IN (`time_not_read`).
- `withdrawn` boolean NOT NULL default false; `gone_at`.
- `provider_modified_at` NOT NULL; `fetched_at` NOT NULL; CHECK (`provider_modified_at` <= `fetched_at`), the clamp; `fetch_id` NOT NULL references fetches.
- Indexes: partial on `fr_document_number` WHERE NOT NULL; on `rg_docket_id`.

**dockets** (ADR 0006)
- `key` UNIQUE NOT NULL: the Regulations.gov docket id, or `<docket>:<frDocNum>` for a catch-all docket matching `/_FRDOC_\d{4}\z/`.
- `agency`, `title`.
- `status` NOT NULL CHECK IN (`agreed`, `hour_differs`, `conflict`, `single_source`, `no_date`, `closed`, `retired`); `rule` NOT NULL.
- `plan_closes_at`, `plan_precision`, CHECK ((`plan_closes_at` IS NULL) = (`plan_precision` IS NULL)); `plan_claim_id` references claims, CHECK ((`plan_claim_id` IS NULL) = (`plan_closes_at` IS NULL)).
- `retired_into_id` references dockets; CHECK ((`status` = 'retired') = (`retired_into_id` IS NOT NULL)).
- `evaluated_at`. Index (`status`, `plan_closes_at`).

**docket_claims** (the stored link)
- `docket_id`, `claim_id` NOT NULL, foreign keys ON DELETE RESTRICT; UNIQUE (`docket_id`, `claim_id`); index on `claim_id`.
- `link_method` NOT NULL CHECK IN (`rg_docket`, `fr_doc_num`) (ADR 0006 explains the name).
- `set_aside_reason` CHECK IN (`gone`, `withdrawn`, `duplicate_posting`, `no_end_date`, `ends_before_start`).

**events** (ADR 0009)
- `id` bigint from a sequence with CACHE 1 (the cursor); `docket_id` NOT NULL references dockets.
- `kind` NOT NULL CHECK IN (`docket.opened`, `docket.deadline_changed`, `docket.status_changed`, `docket.retired`).
- `payload` jsonb NOT NULL (shape: `docs/events/docket.v1.json`); `occurred_at` NOT NULL.
- Index (`docket_id`, `id`). Trigger rejects UPDATE and DELETE.

**settings**: one row, `demo_clock` timestamptz (ADR 0022).

**users** and **sessions** from the authentication generator. **api_tokens**: `user_id`, `name`, `token_digest` char(64) UNIQUE, `last_event_id`, `last_used_at`, `revoked_at`.

## 6. Flow

1. `config/recurring.yml` enqueues `SyncJob("federal_register", "window")` at minute 7, `SyncJob("regulations_gov", "window")` at minute 37, `SyncJob("federal_register", "backfill")` at minute 47, and `SyncJob("regulations_gov", "sweep")` at `17 3 * * * America/New_York`. A complete Regulations.gov window that misses open claims returns their dockets, and `SyncJob` enqueues `SyncJob("regulations_gov", "sweep", dockets)` for them. Every run ends with `Dockets.close_passed`.
2. `limits_concurrency to: 1, key: "#{source}:#{mode}", duration: 15.minutes, on_conflict: :discard` drops an overlapping run of the same source and mode (ADR 0011).
3. `Sources.sync(source, mode, targets:)` builds the requests: the window per agency; Federal Register backfill for the numbers `Dockets.missing_fr_numbers` returns, 20 at a time, singly after a failed batch, skipping a number for 24 hours after its last 3 single-number reads failed; for a sweep, each docket `Dockets.sweepable` returns (open, not a catch-all). `targets` replaces those numbers or dockets; `bin/demo` passes the ones a capture recorded, so a replay asks only for recorded requests.
4. `Transport#get`, 10-second timeouts and no resend, key in the `X-Api-Key` header only; a missing or malformed key raises before any request, without naming the key. Per request, one fetch row:
   - timeout, connection error, unreadable response or 5xx: `failed`;
   - 429: `rate_limited`, and the run stops;
   - 200 whose SHA-256 equals the last body for that `request_key` that has `applied_at`: `unchanged`;
   - any other 200: `ok` with the body, inserted before parsing.
   A run with a failed window request, or a body left unapplied because the apply lock timed out or the database refused it (PostgreSQL's jsonb has no NUL character, for one), raises `Sources::Unavailable` after its other requests finish; `retry_on` runs the job at most 3 times in all, polynomially longer apart (ADR 0012).
5. The parser returns `ClaimData`; a body or document of the wrong shape (a missing `data`, `meta` or required key, a null id or agency, a date that does not parse) marks the fetch `malformed` and applies nothing. Unknown keys are ignored. Federal Register bodies go through `PrintedHour` (section 7).
6. `Dockets.apply`, one transaction:
   1. `SET LOCAL lock_timeout = '30s'`; `SELECT pg_advisory_xact_lock(2664015410)` (`Dockets::APPLY_LOCK_KEY`).
   2. Collapse the batch to one value per (`source`, `source_id`), keeping the greatest version pair.
   3. Pre-read the stored pairs. If some keys match and every match is older, mark the fetch `regressed` and stop (ADR 0005).
   4. `INSERT ... ON CONFLICT (source, source_id) DO UPDATE SET ... WHERE (claims.provider_modified_at, claims.fetched_at) < (EXCLUDED.provider_modified_at, EXCLUDED.fetched_at) RETURNING id`. Omitted rows: equal pair counts as unchanged, older as refused.
   5. Link. A Regulations.gov claim joins its docket (`rg_docket`). A catch-all copy of a number held in a specific docket joins that docket (`fr_doc_num`), and its emptied composite docket is retired into it. A Federal Register claim joins every docket holding its number (2026-19913 joins two); with none, it waits unplaced. When a Regulations.gov claim's docket or cited number changes, its old link goes, and every docket it touched keeps only the Federal Register claims that docket's own claims cite.
   6. After a complete window read (ADR 0013), open claims the window missed queue a sweep of their dockets after commit. A complete sweep that misses a claim sets `gone_at`; a reappearing claim clears it.
   7. `DeadlinePolicy` runs on touched dockets and on dockets whose planned instant has passed by `Dockets::Clock.now`.
   8. A new docket, or a changed status or planned instant, inserts one event.
   9. Set `fetches.applied_at` and the counters. Commit releases the lock.
7. Each run logs one line: source, mode, requests, a count for each fetch status, applied, refused.
8. The consumer polls `GET /api/v1/events?after=N`.

## 7. DeadlinePolicy

`DeadlinePolicy.call(links, now:)`: a plain class with no database access and one table-driven spec (ADR 0008). Set-asides apply per link, first match wins; docket rules then run in order on what remains.

| # | Rule | When | Result |
|---|---|---|---|
| S1 | Gone | a complete sweep no longer returns it | set aside `gone` |
| S2 | Withdrawn | `withdrawn` is true | set aside `withdrawn` |
| S3 | Duplicate posting | a catch-all copy linked into a specific docket | set aside `duplicate_posting` |
| S4 | No end date | `closes_at` is null | set aside `no_end_date` |
| S5 | Ends before it starts | `closes_at` < `starts_at` | set aside `ends_before_start` |
| D1 | Nothing usable | no link left | `no_date` |
| D2 | All past | every usable instant is at or before `now` | `closed`; plan is the latest |
| D3 | Plan | otherwise | the earliest usable instant after `now`; a tie picks the Federal Register |
| D4 | One source | all future claims come from one source | `single_source` |
| D5 | Same instant | one instant | `agreed` |
| D6 | Same day | one Eastern date, different instants | `hour_differs`; the earlier wins |
| D7 | Different days | otherwise | `conflict`; the earliest future wins |

A `day` claim sits at 11:59:59 p.m. Eastern, the convention Regulations.gov's values follow, so a dateless notice and its docket meet at D5.

**PrintedHour** (ADR 0007): find the sentence in `dates` that spells the `comments_close_on` date (for example "December 15, 2026") and match

```
/\b(1[0-2]|0?[1-9])(?::([0-5]\d))?\s*([ap])\.m\.\s+Eastern(?:\s+(?:Standard|Daylight))?\s+Time/
```

Exactly one match, with no other time word in those sentences, gives an `instant` in America/New_York; the date sets the UTC offset and the zone words stay in `closes_raw`. Sentences break only before a capital letter, so "i.e. close of business" stays in its sentence, and a date split across lines still matches. No time words anywhere in `dates`: `day`. A time the pattern misses or that is ambiguous ("midnight", "12 a.m.", "13 p.m.", "P.M.", another zone, two times, a meeting's hours, or a time an abbreviation such as "U.S." splits off from the date): `day` plus `time_not_read`, shown as "A time is printed but was not read". The spec corpus holds the two real 5 p.m. sentences, 2026-21954's dateless "due by November 27, 2026", and `*_injected` variants.

**Worked cases.**
- FR 2026-21420 against CMS-2026-3533-0002: D6, plan Tuesday December 15 at 5:00 p.m. Eastern, 6 h 59 min 59 s before Regulations.gov closes.
- FDA-2026-D-11783 at 3:20 p.m. Eastern on November 27 (list endpoint values): -0009 hits S5, -0005 and -0006 hit S4, then D7 `conflict`, plan 11:59:59 p.m. that night against -0002's December 28. After midnight, D4 applies and a `docket.deadline_changed` event fires.

## 8. Events and API

**Cursor safety** (ADR 0009). Only `Dockets::Apply` inserts events, after the lock, so each writer draws its id after the previous writer committed: once a reader sees N, no smaller id commits later. Rollbacks leave gaps, so consumers read `after`, never `last + 1`. `apply_lock_spec.rb` proves it on two connections and keeps a control example that skips an id without the lock.

**Event payload**: `docs/events/docket.v1.json`. Each event carries `id`, `kind`, `occurred_at`, the docket's key, status, rule, planned instant and precision, and the previous status and instant.

**Feed**: `GET /api/v1/events?after=0&limit=100` (1 to 500) returns `{"events": [...], "next_after": N, "head": M}`, reading the head first and no event past it. The `after` a token sends must be at most the head (422 otherwise) and is stored as `api_tokens.last_event_id`, the acknowledged cursor; lag is `head` minus it. A blank parameter counts as absent.

**Consumer**: `bin/consumer` runs `contrib/consumer/consumer.rb` (net/http, json, fileutils). It applies an event to its local copy only when the id exceeds that docket's stored id, then writes state and cursor through a temporary file and `File.rename`, and only then asks for more. It honours `Retry-After` and backs off up to 60 seconds. Specs inject HTTP: resume after restart, replay from 0 leaves the file byte-identical, 429, a kill before the rename.

**Push webhooks**: not this week (ADR 0010); first in line afterwards.

**Resources** (ADR 0014): `GET /api/v1/dockets?agency=&status=&after=&limit=` (keyset on id, default 50, maximum 200), `GET /api/v1/dockets/:id` (every link's raw value, precision, method, set-aside reason and fetch id), `GET /api/v1/events`. `Api::V1::BaseController < ActionController::API`. URL-versioned, additive change only. The README lists each endpoint.

**Errors**: `application/problem+json` (RFC 9457), `type` `about:blank`, `title` the HTTP phrase: 401 with `WWW-Authenticate: Bearer realm="api"`; 404 (unknown record or route under `/api/v1`); 422 (bad parameter); 429 with `Retry-After: 60`.

**Auth** (ADR 0015): `authenticate_with_http_token`, SHA-256 digest lookup, `revoked_at IS NULL`. Tokens are created, shown once (`Cache-Control: no-store`), listed and revoked by signed-in users.

**Rate limit**: `rate_limit to: 120, within: 1.minute, by: -> { @api_token.id }, scope: "api/v1", store: RATE_LIMIT_STORE, with: -> { render_problem(429, retry_after: 60) }` with an explicit memory store, so it also fires in test, and one scope, so a token's endpoints share one count.

## 9. Screens

1. **Board** (`/`, readable signed out).
   - Replay banner, demo only: the capture clock and its place among the captures; signed in, Previous and Next capture set the demo clock to the adjacent capture's time and run `Dockets.replan`. Only the clock moves; every capture's data stays applied.
   - Tiles: closing today (plan still ahead on today's Eastern date), conflicts, hour differs, claims set aside (each claim once).
   - Filters: agency select, status select, text field, Apply.
   - Table: open dockets by plan-against instant, then those with no date, then closed ones. Columns: plan-against instant in Eastern, docket, Federal Register value, Regulations.gov value, status in words with an icon. Below it: "Federal Register only: awaiting Regulations.gov".
   - Right column: the "Why this date" frame and source freshness.
   - Turbo Frame `board` wraps tiles and table; the form targets it with `data-turbo-action="advance"`, so filters live in the URL.
   - Turbo Frame `why_this_date`; docket links target it with `data-turbo-action="advance"`.
   - `turbo_refreshes_with method: :morph, scroll: :preserve`: Next capture POSTs to `/capture_steps`, which redirects 303 to the referring URL, query string included, and the board morphs.
   - `filter_controller`: submits the text field 300 ms after typing; selects submit through Apply or Enter; writes "N dockets shown" to a `role="status"` region outside the frame.
   - `panel_controller`: focuses the panel heading (`tabindex="-1"`) on `turbo:frame-load`; Esc (`keydown.esc@window`), outside a form field, restores the placeholder from a Stimulus value and returns focus to the opener found by `data-docket-id`; on `turbo:frame-missing` shows "Could not load this docket. Open its page." as an alert.
2. **Docket page** (`/dockets/:id`): the same partial, every link with its rule, the docket's events and its fetches. Works without JavaScript.
3. **Sources** (`/sources`): last applied read per source, 24-hour status counts, failed job executions, the last 50 fetches; a fetch page shows the first 4 KB of body and an "Injected" badge where relevant.
4. **Change feed** (`/events`): the last 100 events, the head id, each token's acknowledged cursor and lag.
5. **Sign in** and **API tokens**; styled 404, 422 and 500 pages.

Keyboard and WCAG 2.1 AA: native controls only; a skip link; one `:focus-visible` style (3 px `#1d4ed8` outline, 6.7:1 on white); status never by colour alone; table `<caption>` and `scope`. `spec/a11y/contrast_spec.rb` computes every pair in the one palette file, the `@theme` block of `app/assets/tailwind/application.css` (4.5:1 for text, 3:1 for borders and the focus ring), and fails on a view that uses a colour outside it. `spec/a11y/structure_spec.rb` checks every page for a language, one `h1`, a skip link to `main`, captioned tables with scoped headers and labelled controls. A keyboard-only system spec tabs to a docket, presses Enter, finds focus on the panel heading, presses Esc and finds focus back on the link.

## 10. Failure states

Data:
- **Provider down**: `failed`; up to 3 attempts; then the next hourly run. Last good claims stay.
- **Rate limited**: `rate_limited`; the run stops; no retry inside the hour; the Sources page says when.
- **Malformed or schema changed**: `malformed`, nothing applied, body kept; after a parser fix, `bin/rails sources:reparse[FETCH_ID]` applies it as a new fetch row naming the old one.
- **Crash between store and apply**: the body has no `applied_at`, so the next identical read applies it.
- **Late**: an unplaced Federal Register claim shows "awaiting Regulations.gov"; a missing Federal Register number is backfilled and reads "awaiting Federal Register 2026-24021" meanwhile.
- **Poison document**: a number failing 3 times running is skipped for 24 hours and listed on Sources.
- **Duplicated**: `unchanged`; a guarded no-op; S3 for catch-all copies.
- **Corrected**: a newer version pair updates the claim; `docket.deadline_changed` carries both instants.
- **Out of order or stale**: refused and counted; an all-older response is `regressed`; future stamps are clamped to `fetched_at`.
- **Vanished early**: sweep, then S1; reversible.
- **Bad dates**: S4, S5, `time_not_read`.
- **Endpoint disagreement**: the list endpoint only; `docs/providers.md` records the detail read.

UI:
- **Empty**: "No dockets match these filters. Clear filters." Clear filters reloads the whole page, so the form clears too. Before any docket: "No dockets yet. They appear after the first Regulations.gov read."
- **Stale**: three hours without an applied or unchanged read raises an amber banner naming the source and its last good read; values stay, marked "as of", because an old deadline is still the best plan.
- **Error**: the 500 page, the frame-missing message, problem+json from the API.
- **No permission**: signed out, Next capture and `/api_tokens` redirect to sign-in with "Sign in to replay captures"; the API answers 401.

## 11. Stack and gems

- Ruby 4.0.10; after a 15-minute day-1 time box, Ruby 3.4.13 if any gem needs a workaround (ADR 0018).
- Rails 8.1.4.1, generated with `rails new docket_clock -d postgresql --css tailwind -T --skip-kamal`.
- PostgreSQL 18.7 in CI on `ubuntu-24.04`; `bin/setup` requires 17 or newer.
- Rails defaults kept: Solid Queue and Solid Cache in the primary database (ADR 0021), Propshaft, importmap, turbo-rails, stimulus-rails, tailwindcss-rails, Brakeman, bundler-audit, rubocop-rails-omakase, `config/ci.rb` with an added RSpec step.
- Added gems, one reason each: `rspec-rails` (the stated test framework); `capybara` and `selenium-webdriver` if `-T` leaves them out (keyboard and focus specs need a real browser); `bcrypt` (the authentication generator's `has_secure_password` hashes people's passwords with it; API tokens use SHA-256, ADR 0015).
- Rejected: faraday and faraday-retry (a small transport plus `retry_on`), webmock (the live transport raises in test), factory_bot_rails (fixtures plus `ClaimData` builders), json_schemer (a plain spec against `docs/events/docket.v1.json`), packwerk (the boundary spec), circuit breakers (hourly cadence and 3 retries cap load).

## 12. The demo

`bin/setup --skip-server && bin/demo`, offline, on macOS, Linux and WSL2. `bin/demo` refuses to run unless `RAILS_ENV` is development and the database name ends in `_development`, prints the database it will reset, empties every app table (people and tokens included) and the consumer's state, replays every capture in order through `Sources.sync` with the replay transport and the demo clock set to each capture time (reporting a capture that lacks a request and going on), leaves the clock at the last one, prints a login, a token and the consumer command, and starts Puma with no job worker.

Five minutes:
1. The board. 2026-21420 reads "Hour differs"; its panel quotes the printed sentence, both raw values, rule D6 and both fetches.
2. Previous capture to November 27 (if Ty recorded it): FDA in conflict. Next capture: the plan moves to December 28, the Change feed shows `docket.deadline_changed`, and the consumer prints it.
3. The FDA docket page: -0009 set aside as "ends before it starts", beside the detail endpoint's null; -0005 and -0006 "no end date given".
4. Sources: a truncated `*_injected.json` body, badged Injected, shows `malformed`; the board keeps its last good data.
5. Ctrl-C the consumer and restart it: it resumes after its saved id and its state file is unchanged.

## 13. The six marks

| Mark | Evidence in the repository |
|---|---|
| Senior backend | `app/models/dockets/apply.rb` and its spec (replaying a recording twice adds no rows; older reads are refused; a duplicate inside one batch does not abort); `spec/db/constraints_spec.rb`; keyset and problem+json request specs; `docs/performance.md` |
| Distributed systems, event-driven | the events table, the lock and `apply_lock_spec.rb`; the pull feed; `bin/consumer` and its crash specs; Solid Queue as its own process with `limits_concurrency`; GitHub Actions running `bin/ci` |
| Systems thinking | `DeadlinePolicy` and its table spec; `docs/scaling.md` (request budget, window against sweep, body retention, what changes at 10 and 100 agencies); the ADRs |
| Data integration and quality | parsers specified on real recordings; `docs/providers.md` tying each problem to a fixture; the `PrintedHour` corpus; fetch statuses and the version-pair guard |
| Ownership and communication | a README that opens on the 5 p.m. gap; `docs/explainer.md` for a regulatory-affairs reader; `docs/runbook.md`, one entry per failure state; a section on how AI was used |
| Bias for action | the `v0.4-minimum` tag; `docs/cuts.md`; pull requests near 400 lines with the failing spec as the first commit |

**What it does not prove:** microservices; production operation; scale (two agencies, a few hundred records); five years of anything; legal correctness; real users. The distributed-systems mark rests on one worker, one feed and one consumer: reasoning about ordering and redelivery, not a track record. Say exactly that when asked.

## 14. Open risks

- Values may change before Ty records them; the README then cites the values read on 2026-11-27 as reads, with dates.
- 2026-24021 may stay unreadable at the Federal Register.
- Documents without a Federal Register number (-0002) reach the board only through their docket.
- The catch-all rule rests on CMS_FRDOC_0001 alone; check FDA's catch-all docket on day 1.
- `filter[agencyId]` and `filter[commentEndDate]` on documents worked in live reads but are not on GSA's documentation page.
- The future `lastModifiedDate` reading on -0002 is unexplained.
- Ruby 4 with capybara and selenium-webdriver is untested until S1.
- The name check was two web searches and a rubygems read, not a trademark search.
