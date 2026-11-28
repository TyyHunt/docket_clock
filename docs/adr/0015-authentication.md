# ADR 0015: Generator sessions for people, digested bearer tokens for programs

Status: Accepted 2026-11-28.

## Context

The Rails 8 authentication generator is cookie-session only. The API needs tokens, and the 401 must follow the problem+json contract.

## Decision

The generator handles UI sign-in and password reset, with one seeded demo user and no sign-up. The API base controller includes ActionController::HttpAuthentication::Token::ControllerMethods and calls authenticate_with_http_token; on failure it renders problem+json 401 with WWW-Authenticate: Bearer realm="api". Tokens are SecureRandom.urlsafe_base64(32), shown once on a page sent with Cache-Control: no-store, stored only as a SHA-256 hex digest (UNIQUE), looked up by digest, filtered on revoked_at IS NULL, and revoked by a keyboard-operable DELETE. The api.data.gov key lives in credentials or REGULATIONS_GOV_API_KEY and travels only in the X-Api-Key header.

## Alternatives rejected

Devise; plaintext has_secure_token; bcrypt for tokens; authenticate_or_request_with_http_token.

## Consequences

A leaked table exposes no usable token. Unsalted SHA-256 is correct for a 256-bit random secret and the lookup compares hashes, so no secure_compare is needed; if a literal comparison is ever written, it uses ActiveSupport::SecurityUtils.secure_compare.
