# ADR 0006: The docket is the unit, linked by stored rows

Status: Accepted 2026-11-28.

## Context

One FDA docket held a guidance, a notice, an extension and two extension requests with different dates (FDA-2026-D-11783). One Federal Register notice belonged to two dockets (2026-19913). Catch-all dockets such as CMS_FRDOC_0001 repeat documents.

## Decision

A docket's key is the Regulations.gov docket id, or the catch-all docket plus frDocNum. docket_claims rows carry foreign keys, UNIQUE (docket_id, claim_id), a link_method CHECK (rg_docket, fr_doc_num) and a set-aside reason. The column is link_method, not method, because an attribute named method would replace Ruby's Object#method on every link. Links use exact frDocNum only. A Federal Register claim with no Regulations.gov match waits unplaced. dockets.status is NOT NULL; plan_claim_id, retired_into_id and events.docket_id carry foreign keys with ON DELETE RESTRICT; CHECK ((plan_closes_at IS NULL) = (plan_precision IS NULL)).

## Alternatives rejected

String joins on fr_number; identity by Federal Register number; fuzzy title or RIN matching with a review queue.

## Consequences

A wrong link cannot silently move a deadline. A Federal Register notice is invisible on the board until Regulations.gov posts it, shown as 'awaiting Regulations.gov'.
