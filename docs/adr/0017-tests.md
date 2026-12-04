# ADR 0017: Test first, on recorded real responses

Status: Accepted 2026-11-28.

## Context

The parsers and the deadline rules can only be trusted against what the providers actually send. The suite has to be small enough to explain line by line.

## Decision

Every change's first commit is its failing spec.

`config/ci.rb` gains three steps after the generated security steps (`rails new -T` removes the generated test step):

- Tests: RSpec runs `bundle exec rspec --tag '~type:system' --tag '~concurrency'`, with a budget of 60 seconds and no example over 2.
- Tests: System runs `--tag type:system`.
- Tests: Concurrency runs `--tag concurrency`.

Recordings:

- `bin/record` writes one capture per run to `spec/fixtures/files/providers/<UTC start time, to the second>/<source>/<mode>-<label>-<page>.json`, and keeps nothing if any request raises or the run is interrupted. It reads the api.data.gov key from `REGULATIONS_GOV_API_KEY`.
- Each recording has a `.meta.json` sidecar with the source, mode, exact `request_key`, HTTP status, response headers and `fetched_at`, so replay matches on `request_key`, not the file name. Synthetic cases end in `_injected`.
- The replay transport raises on a request with no recording and names it. The live transport raises in test.
- A spec scans every recording and sidecar for `api_key=`, a JSON field named `X-Api-Key` and the configured key value.

Specs:

- Rails fixtures cover users and API tokens only. Other specs build `ClaimData` values with plain helpers.
- The golden file is `spec/golden/dockets.yml`, at most 10 dockets, rewritten only with `UPDATE_GOLDEN=1`.
- `constraints_spec` runs one example per violation.
- Request specs cover every server-rendered state, including empty, stale and failure views. System specs cover one smoke path and what only a browser can show: keyboard focus, Stimulus controllers and the morph keeping scroll.
- System specs use `driven_by :headless_chrome_for_testing`, a driver registered in `spec/support/chrome.rb`, and skip with a printed reason when Chrome is missing.

## Alternatives rejected

VCR cassettes; webmock stubs; factory_bot factories; Rails fixtures :all with the golden file under spec/fixtures.

## Consequences

Recordings are reviewed like code. A fresh clone stays green without Chrome; CI runs everything.
