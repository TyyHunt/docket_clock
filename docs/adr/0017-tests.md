# ADR 0017: Test-first slices on recorded real responses

Status: Accepted 2026-11-28.

## Context

Reviewers judge a repository built with an AI assistant by whether its author drove the tests. The history must show red before green, and the suite must be one its author trusts and can explain line by line.

## Decision

Every slice's first commit is its failing spec. config/ci.rb gains three steps after the generated security steps (rails new -T removes the generated test step): 'Tests: RSpec' runs bundle exec rspec --tag '~type:system' --tag '~concurrency', 'Tests: System' runs --tag type:system and 'Tests: Concurrency' runs --tag concurrency. Recordings live in spec/fixtures/files/providers with .meta.json sidecars (file_fixture); synthetic cases end in _injected. bin/record writes one capture per run to spec/fixtures/files/providers/<UTC start time, to the second>/<source>/<mode>-<label>-<page>.json and keeps nothing if any request raises or the run is interrupted, and each sidecar holds the source, mode, exact request_key, HTTP status, response headers and fetched_at, so replay matches on request_key rather than file name. It reads the api.data.gov key from REGULATIONS_GOV_API_KEY. The replay transport raises on a request with no recording, naming it; the live transport raises in test. A spec scans every recording and sidecar for api_key=, a JSON field named X-Api-Key and the configured key value. Rails fixtures cover users and api_tokens only; other specs build ClaimData values with plain helpers. The golden file is spec/golden/dockets.yml, at most 10 dockets, regenerated only with UPDATE_GOLDEN=1. constraints_spec runs one example per violation. Request specs cover every server-rendered state, including empty, stale and failure views; system specs are limited to one smoke spec and behaviour only a browser can observe (keyboard focus, Stimulus controllers, the morph keeping scroll). System specs use driven_by :headless_chrome_for_testing, a Capybara driver registered in spec/support/chrome.rb, are tagged type: :system and skip with a printed reason when Chrome is missing; bin/ci runs the fast suite first (budget under 60 seconds, no example over 2 seconds), then :system, then :concurrency.

## Alternatives rejected

VCR cassettes; webmock stubs; factory_bot factories; Rails fixtures :all with the golden file under spec/fixtures.

## Consequences

Recordings are reviewed like code and carry real provider mess. A reviewer's fresh clone stays green without Chrome; CI runs everything.
