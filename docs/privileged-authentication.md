# Privileged Authentication

Status: implementation specification
Last updated: 2026-08-13

## Purpose

IDSW Talks keeps email magic links as the first factor for every account. A user who has a privileged conference role must also verify an account-level WebAuthn passkey before the current 30-day session can use that role. Speaker and reviewer access remains available after magic-link sign-in without passkey verification.

The protected roles are `owner`, `organizer`, and `program_lead`. Role checks remain conference-scoped even though passkey elevation applies to the whole account session.

## Session states

A database session has three distinct states:

1. **Authenticated** — created by a valid email magic link. It permits ordinary speaker and reviewer work.
2. **Elevated** — created when a passkey assertion with required user verification succeeds. It lasts only until the session's fixed expiry and never slides with activity.
3. **Fresh step-up** — created by a successful assertion for an exact high-impact operation. It lasts five minutes and does not extend the session.

Possessing a privileged role never implies either elevated state. Removing a role takes effect on the next conference authorization check.

## WebAuthn ceremonies

Passkeys belong to accounts and may be synced, device-bound, or hardware credentials. Accounts may have multiple named passkeys. Registration does not require attestation. Registration and assertion both require WebAuthn user verification.

Every server-generated ceremony:

- belongs to one user and one database session;
- names one exact operation: `registration`, `elevation`, or a step-up operation;
- expires after five minutes;
- is consumed before its first verification attempt, whether verification succeeds or fails;
- stores no raw token or credential private material in audit events.

The application uses the maintained `webauthn` Ruby library for option generation and cryptographic verification. Controllers call the `PasskeyAuthentication` module; they do not handle WebAuthn verification rules directly.

## Enrollment and recovery

Existing privileged users enroll only through a console-issued bootstrap link. There is no deployment grace period. A bootstrap link is short-lived, single-use, bound to one account, and requires an authenticated session for the same email before registration starts.

Normal organizer enrollment begins with a 24-hour owner invitation. The invite grants no role until the invited email is proven and a passkey is enrolled. Direct owner invitations are forbidden. Program-lead invitations follow the same rule unless the account already owns a passkey, in which case an owner may activate the role after fresh step-up.

Lost-all-passkeys recovery is console-only. Recovery revokes all credentials and active sessions before issuing a replacement enrollment link.

## Role authority

- `owner` includes organizer capabilities and privileged membership management.
- Only an owner with fresh step-up may invite or remove organizers, grant or remove `program_lead`, promote an organizer to owner, or globally revoke another privileged user's sessions.
- The last owner of a conference cannot be removed or demoted.
- `program_lead` may compare reviews, reveal identity at the approved stage, shortlist proposals, and record decisions. It does not imply CFP setup, reviewer administration, outbox, or role management.
- `reviewer` is not passkey-protected.

## High-impact operations

The following require an exact-operation assertion no more than five minutes old: identity reveal; shortlist or decision changes; bulk assignment changes; reviewer-role changes; decision-email sends; organizer and program-lead role changes; owner promotion or demotion; global session revocation; and deleting any passkey other than the last credential.

Deleting the last passkey is forbidden. Deleting another passkey revokes every active session for that account. Conference owners cannot delete another user's account-level credentials.

## Notification and audit requirements

Passkey addition or deletion, global session revocation, and console recovery start queue an immediate security email through the audited email outbox. Notification failure never rolls back the security action. The message includes time, browser, and approximate IP context and contains no authentication or reversal link.

Audit events cover enrollment, authentication success and failure, elevation, step-up, credential changes, invitations, role changes, recovery, and session revocation. Challenges, raw enrollment tokens, public-key material, and credential identifiers are excluded or redacted.

## Delivered milestones

1. Session state, WebAuthn credentials and ceremonies, console bootstrap links, registration, elevation, and privileged-route enforcement.
2. Multiple named passkeys, fresh-step-up addition and deletion, last-passkey protection, global session revocation, and queued security notifications.
3. Owner-created organizer and program-lead invitations, invitation acceptance and passkey enrollment, separate owner promotion, role removal, last-owner protection, and console-only recovery.
4. Review-domain work: reviewer roles and invitations, assignments, blind queue, versioned rubrics, conflicts, progress, comparison, shortlist, and identity-reveal step-up gates.

Acceptance tests prove that magic-link-only privileged sessions are denied, passkey elevation succeeds, expired or reused ceremonies fail, ordinary speaker access remains intact, credential and role safeguards hold, and the complete review flow preserves its blind-review rules.
