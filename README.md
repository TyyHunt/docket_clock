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

## Test it

```sh
bin/ci
```

This runs, in order: setup, RuboCop, bundler-audit, the importmap audit, Brakeman, the fast specs and the browser specs. GitHub Actions runs the same command on every pull request.

- Fast specs: `bundle exec rspec --tag ~type:system`
- Browser specs: `bundle exec rspec --tag type:system`. They need Chrome installed and skip with a message without it. The first run downloads Chrome for Testing 157, which [ADR 0018](docs/adr/0018-versions-and-gems.md) pins.
