# Providers and their documented problems

Each problem below must end up tied to a recorded fixture in `spec/fixtures/files/providers/` (add the fixture path in the last column as slices land). "Read" means a live read on 2026-11-27 between about 19:30 and 20:40 UTC. Anything not confirmed at the provider is marked unverified.

## Federal Register API v1

- Docs: https://www.federalregister.gov/reader-aids/developer-resources/rest-api
- Auth: none ("No API keys are needed"). Rate limit: none published.
- Window request, one per agency:
  `GET https://www.federalregister.gov/api/v1/documents.json?conditions[agencies][]=<slug>&conditions[comment_date][gte]=<today, Eastern>&per_page=100`
  Agency slugs: `centers-for-medicare-medicaid-services`, `food-and-drug-administration`.
  The app adds `&page=N` and names its fields with `fields[]` (document_number, title, type, agencies, publication_date, comments_close_on, dates, html_url), on this request and on backfill.
- Backfill by number: `GET https://www.federalregister.gov/api/v1/documents/{n1,n2,...}.json`. Several numbers come back as `results`; one number is expected to come back as the document itself, unwrapped (unverified until a capture holds one), and the parser accepts both.
- Paging: "you can only paginate through the first 2000 results".
- Terms: "not an official legal edition of the Federal Register"; no NARA or OFR logos in the UI.

| # | Problem | Evidence | Fixture |
|---|---|---|---|
| FR1 | `comments_close_on` is a date; any hour sits only in the `dates` prose. 2026-21420 prints "no later than 5 p.m. Eastern Standard Time on December 15, 2026." | https://www.federalregister.gov/api/v1/documents/2026-21420.json (read) | |
| FR2 | `fields[]` returns only the fields named; naming `dates` and `comments_close_on` without `document_number` drops the number | read | |
| FR3 | The embedded `regulations_dot_gov_info` is a stale copy: on 2026-21420 it was checked 2026-10-22T08:55:04Z and carries another rule's title; on 2026-21954 it shows the UTC date. The app never uses it. | 2026-21420.json, 2026-21954.json (read) | |
| FR4 | Some single-document reads fail with a client error (2026-24021; 2026-22812 in one session and in 2 of 13 reads in another). Cause unverified. | reads | |
| FR5 | A dateless notice: 2026-21954 says "due by November 27, 2026" with no hour | 2026-21954.json (read) | |
| FR6 | Correction notices can carry `correction_of: null` (2026-22807) | read | |

## Regulations.gov API v4

- Docs: https://open.gsa.gov/api/regulationsgov/ and https://api.data.gov/docs/developer-manual
- Auth: api.data.gov key, sent in the `X-Api-Key` header. Registered key: 1,000 requests an hour. `DEMO_KEY`: 30 an hour and 50 a day per IP. Over the limit: HTTP 429 `OVER_RATE_LIMIT`. Responses carry `X-RateLimit-Limit` and `X-RateLimit-Remaining`.
- Window request, one per agency:
  `GET https://api.regulations.gov/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=<today, Eastern>&page[size]=250&page[number]=N`
  `filter[agencyId]` and `filter[commentEndDate]` on documents worked in live reads but are not listed for documents on the GSA page (unverified as documented features).
- Docket sweep: `filter[docketId]=<id>`.
- Paging: `page[size]=250`, `page[number]` 1 to 20, so 5,000 records a query. Default page size 25.
- The `lastModifiedDate` filter "is in beta and may be removed" (GSA), so the app does not depend on it.
- Terms: "The API key may be disabled if an API key holder is determined to have violated these Terms of Participation." The app reads only documents and never touches comments.

| # | Problem | Evidence | Fixture |
|---|---|---|---|
| RG1 | `commentEndDate` is UTC: `2026-12-16T04:59:59Z` is 11:59:59 p.m. Eastern on December 15. A UTC date is one day late. | CMS-2026-3533-0002 (read) | |
| RG2 | List and detail endpoints disagree for FDA-2026-D-11783-0009 at the same modify time: list `2026-10-29T03:59:59Z`, detail `null`. The app reads only the list. | reads | |
| RG3 | An end date before the start date: -0009 starts `2026-11-27T05:00:00Z` and (list) ends `2026-10-29T03:59:59Z` | FDA-2026-D-11783 list (read) | |
| RG4 | Several closing times in one docket: -0001 ends `2026-11-28T04:59:59Z`, -0002 (Guidance, no `frDocNum`) ends `2026-12-29T04:59:59Z`, -0005 and -0006 (Request for Extension) are null | FDA-2026-D-11783 list (read) | |
| RG5 | Catch-all docket: 2026-21151 appears in both CMS-2026-3763 and CMS_FRDOC_0001 | CMS window (read) | |
| RG6 | A `lastModifiedDate` later than the reader's clock (-0002 read `2026-11-27T21:06:15Z` at about 20:19 UTC). Which clock was wrong is unverified. | read | |
| RG7 | Pre-publication postings have `frDocNum: null`; one FR notice can map to two RG documents and a withdrawn third (2026-21891) | read | |
| RG8 | "Agency configured fields can be updated by an agency at any point in time" | GSA documentation | |

## The two sources are not independent

They are two agencies' records of one event, cross-referenced by the Federal Register document number. The app reconciles them; it does not treat either as a measurement of the other. The README says so.

## Request budget

Per hour: 2 Federal Register window reads, about 1 backfill read, 2 Regulations.gov window reads of 1 to 2 pages each. Daily: one docket sweep per open docket (CMS and FDA together held a few dozen open dockets on 2026-11-27, unverified count). Total stays far under 1,000 Regulations.gov requests an hour, and under `DEMO_KEY`'s 50 a day only if the sweep is skipped, so register a key.
