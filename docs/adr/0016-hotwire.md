# ADR 0016: Two frames, morph refresh, two Stimulus controllers

Status: Accepted 2026-11-28.

## Context

The UI uses Turbo and Stimulus, which ship with Rails. The board must update in place, stay keyboard operable and meet WCAG 2.1 AA.

## Decision

Turbo Frames board and why_this_date with data-turbo-action advance so filters and the open docket live in the URL. turbo_refreshes_with method: :morph, scroll: :preserve on the board and docket pages; Next and Previous capture POST, redirect with 303 to the exact current URL including its query string, and the board morphs. filter_controller submits the text field 300 ms after typing; selects submit only through Apply or Enter; it writes 'N dockets shown' to a role=status region outside the frame. panel_controller focuses the panel heading on turbo:frame-load, closes on keydown.esc@window, returns focus by finding the opener's data-docket-id, and shows a message on turbo:frame-missing. Turbo Stream broadcasts are stretch.

## Alternatives rejected

Turbo Stream broadcasts over Solid Cable as core; a client-side table library; auto-submitting selects.

## Consequences

Server-rendered HTML, no socket. Auto-submitting a select is failure F36 under WCAG 3.2.2. A system spec proves the morph keeps filters and scroll after Next capture.
