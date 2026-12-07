# ADR 0018: Current versions, Rails defaults, four added gems

Status: Accepted 2026-11-28.

## Context

Every gem has to earn its place. Ruby 4.0 is new and none of the test gems declare support for it.

## Decision

Ruby 4.0.10, falling back to Ruby 3.4.13 (both released 2026-11-18 with security fixes) if a gem needs a workaround; .ruby-version committed. Rails 8.1.4.1. PostgreSQL 18 in CI (the postgres:18 service image and the PGDG postgresql-client-18) on ubuntu-24.04 (Chrome preinstalled on that runner image); bin/setup requires 17 or newer and prints one line if not. Rails defaults kept: Solid Queue, Solid Cache, Propshaft, importmap, turbo-rails, stimulus-rails, tailwindcss-rails, Brakeman, bundler-audit, rubocop-rails-omakase, config/ci.rb. Removed: the Dependabot configuration rails new writes; bundler-audit in bin/ci fails the build on a gem with a known vulnerability, and every version change is made by hand with its reason in this record. Added: rspec-rails (the stated test framework), capybara and selenium-webdriver if -T leaves them out (keyboard and focus specs need a real browser), and bcrypt, because the Rails authentication generator's has_secure_password hashes people's passwords with it (API tokens use SHA-256 instead, ADR 0015). A system smoke spec must pass in Actions, on WSL2 and on macOS.

## Alternatives rejected

faraday, faraday-retry, webmock, factory_bot_rails, json_schemer, packwerk; PostgreSQL 19.0 (shipped 2026-11-19); accepting PostgreSQL 14 locally.

## Consequences

pg_dump 18 writes `SET transaction_timeout = 0;` into structure.sql, a setting PostgreSQL 16 and older reject, which is why 17 is the floor. Selenium Manager needs network on first use to fetch a driver and Chrome for Testing 157. System specs pin that browser in the driver registered in spec/support/chrome.rb, because Rails' driven_by :selenium picks the installed Chrome before its options block runs. The same driver passes --no-sandbox: Ubuntu 24.04, the CI runner's system, blocks the user namespaces a downloaded Chrome for Testing needs for its sandbox, and the browser only ever loads the app under test. The pin stays until a Capybara release fixes https://github.com/teamcapybara/capybara/issues/2865: Capybara 3.40.0 resets each session with Storage.clearDataForOrigin on origin "*", which Chrome 158 rejects.

## Version changes

2026-12-04: image_processing 1.14.0 to 2.2.2, because bundler-audit reported two critical advisories against 1.14.0 (GHSA-jm85-wxjw-3vv5 and GHSA-v99p-m5vm-fqqc) and only 2.x fixes them. 2.x no longer depends on mini_magick or ruby-vips, so both leave the bundle; the app has no Active Storage attachments, so nothing processes images.

2026-12-04: image_processing and jbuilder removed, and Active Storage, Action Mailbox and Action Text turned off. The app uses none of them, and the files now match what rails new writes with --skip-active-storage --skip-action-mailbox --skip-action-text --skip-jbuilder. Their routes go too, among them Active Storage's direct-upload endpoint, which answered without sign-in.

2026-12-07: websocket-driver 0.9.1 to 0.9.2, because bundler-audit reported two advisories against 0.9.1 (GHSA-q3c8-h5pg-2836 and GHSA-xr87-hm5c-qpwp). Action Cable depends on it, so it updates with `bundle update websocket-driver --conservative` and nothing else in the bundle moves.
