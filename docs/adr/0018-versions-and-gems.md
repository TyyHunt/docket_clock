# ADR 0018: Current versions, Rails defaults, three added gems

Status: Accepted 2026-11-28.

## Context

Rule 2: every gem earns its place. Ruby 4.0 is new and none of the test gems declare support for it.

## Decision

Ruby 4.0.10 with a 15-minute day-1 time box, then Ruby 3.4.13 (both released 2026-11-18 with security fixes) if any gem needs a workaround; .ruby-version committed. Rails 8.1.4.1. PostgreSQL 18.7 in CI on ubuntu-24.04 (Chrome preinstalled on that runner image); bin/setup requires 17 or newer and prints one line if not. Rails defaults kept: Solid Queue, Solid Cache, Propshaft, importmap, turbo-rails, stimulus-rails, tailwindcss-rails, Brakeman, bundler-audit, rubocop-rails-omakase, config/ci.rb. Added: rspec-rails (the stated test framework), capybara and selenium-webdriver if -T leaves them out (keyboard and focus specs need a real browser). S1 includes one system smoke spec run green in Actions, on WSL2 and on macOS.

## Alternatives rejected

faraday, faraday-retry, webmock, factory_bot_rails, json_schemer, packwerk; PostgreSQL 19.0 (shipped 2026-11-19); accepting PostgreSQL 14 locally.

## Consequences

A structure.sql from pg_dump 18 may carry settings older servers reject (recalled, unverified), which is why 17 is the floor. Selenium Manager needs network on first use to fetch a driver.
