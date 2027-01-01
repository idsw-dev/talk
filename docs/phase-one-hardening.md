# Phase 1 Hardening Inventory

Status: P0/P1/P2 implementation passes complete
Last updated: 2026-06-07

Phase 1 is implemented as a submissions-first vertical slice. This inventory lists the hardening work to complete before starting Phase 2 review-system implementation.

## Implementation Status

- P0 implementation pass completed on 2026-06-07: login-link retry copy and IP burst coverage, explicit expired-session handling, session/login-token cleanup tasks, draft validation feedback, custom question edit/deactivate/reorder controls, and organizer email outbox/retry UI.
- P1 implementation pass completed on 2026-06-07: organizer audit visibility, proposal audit context, audit redaction/truncation tests, publish checklist enforcement, fixed-option removal protection, explicit proposal link/co-speaker row controls, and visible focus states.
- P2 implementation pass completed on 2026-06-07: SQLite and failed-email maintenance tasks, local operator guide, improved empty states, CFP closed/not-open copy, submission success copy, and blind-review guidance in speaker flows.

## Priority Key

- P0: Required before real CFP usage.
- P1: Should complete before Phase 2 to avoid compounding weak foundations.
- P2: Useful polish or operational follow-up that can run alongside early Phase 2 work if needed.

## Open Decisions

These choices need product/operator confirmation before implementation starts.

| Decision | Recommended default | Why it matters |
| --- | --- | --- |
| Login-link rate limits | Keep current baseline: 5 requests per email/IP per 15 minutes, 20 requests per IP per hour. | Determines support burden and abuse resistance. |
| Organizer login bypass | No bypass in-app; use console/admin intervention only. | Avoids creating a privileged path that weakens auth. |
| Session lifetime | 30 days, with cleanup task for expired sessions. | Balances low-friction speaker access with stale-session risk. |
| Required speaker profile fields | Keep current required fields: name, bio, location/timezone. | Controls how much speaker identity data must exist before final submission. |
| Draft validation policy | Draft saves should allow incomplete required fields, but reject malformed URLs/emails that are filled in. | Prevents broken data while preserving low-friction drafting. |
| Custom question deletion | Do not hard-delete answered questions; deactivate them. | Preserves submitted proposal history and auditability. |
| Custom question editing after answers exist | Allow label/help-text edits, but lock type/options unless explicitly migrated. | Prevents invalidating stored answers. |
| Publish checklist | Require conference basics, CFP dates, at least one track, one format, one audience level, and email templates. | Prevents malformed public CFP pages. |
| Email retry behavior | Create a new auditable retry attempt while linking it to the failed delivery. | Keeps delivery history clear and avoids overwriting failures. |
| Email retry body | Re-render from the current template at retry time, while keeping the original body snapshot. | Lets operators fix templates before retrying without losing history. |
| Audit visibility audience | Organizer-only internal view for Phase 1. | Gives operators enough traceability without building a full admin product. |
| Audit event detail | Show action, actor, target, timestamp, metadata, and truncated before/after snapshots. | Determines how useful audit UI is for support/debugging. |
| Maintenance tasks | Add manual rake tasks first, not scheduled jobs. | Keeps production operations simple before staging choices are finalized. |

## P0 - Production-Critical Hardening

### 1. Improve Login Rate Limiting

Current state:

- Login-link requests are rate limited by email/IP and broader IP bursts using persisted `login_tokens`.

Hardening work:

- Tune limits and copy for expected community traffic.
- Add clear retry guidance after limit is hit.
- Add tests for IP-wide burst limiting, not only email/IP limiting.
- Decide whether organizer accounts need a separate emergency bypass path.

Acceptance:

- Repeated login attempts get a clear non-leaky message.
- Legitimate speakers understand when they can try again.
- Tests cover both email/IP and IP-wide limits.

### 2. Strengthen Token And Session Security

Current state:

- Login tokens store only SHA-256 digests.
- Sessions are database-backed and referenced by signed browser cookie.

Hardening work:

- Add explicit session expiry behavior in UI.
- Add cleanup job or rake task for expired tokens and sessions.
- Add tests for expired tokens, reused tokens, revoked sessions, and expired sessions.
- Confirm cookie flags in production: `httponly`, `secure`, and `same_site`.

Acceptance:

- Expired/reused login links cannot create sessions.
- Revoked/expired sessions cannot access protected pages.
- Old token/session rows can be cleaned safely.

### 3. Improve Submission Validation Feedback

Current state:

- Final submission is blocked until required proposal fields and speaker profile fields are complete.
- Preview displays missing submission requirements.

Hardening work:

- Show field-level errors in the proposal editor.
- Route speakers directly to missing profile fields when profile blocks submission.
- Distinguish draft-save validation from final-submit validation.
- Add validation coverage for proposal links, co-speaker email, custom URL answers, and required custom questions.

Acceptance:

- A speaker can understand exactly what blocks final submission.
- Invalid optional draft fields do not produce confusing final-submission language.
- Required custom questions reliably block submission when unanswered.

### 4. Add Custom Question Management

Current state:

- Organizers can add custom questions during setup.

Hardening work:

- Add edit, deactivate, and reorder controls.
- Prevent unsafe deletion when answers already exist.
- Add identity-leak warning for reviewer-visible questions.
- Add tests for select questions requiring options.

Acceptance:

- Organizers can correct setup mistakes without database edits.
- Questions with existing answers are preserved or safely deactivated.
- Blind-review risks are visible before publishing.

### 5. Add Email Outbox And Retry UI

Current state:

- Email attempts create `email_deliveries`.
- Simulated mode records rendered body snapshots.
- Real Mailgun mode exists behind environment variables.

Hardening work:

- Add organizer-facing email outbox.
- Show pending, sent, and failed delivery states.
- Add retry action for failed deliveries.
- Add tests for simulated success and provider failure.
- Add safe display for body snapshots.

Acceptance:

- Organizer can diagnose failed login/submission/co-speaker emails.
- Retrying a failed email creates or updates auditable delivery state.

## P1 - Phase 2 Foundation Hardening

### 6. Add Audit Visibility

Current state:

- Audit events are written to a separate audit SQLite database.
- Long text snapshots truncate at 4,000 characters.

Hardening work:

- Add internal organizer/admin audit view.
- Show recent audit events on organizer proposal detail.
- Add filters by action, actor, target, and date.
- Add tests for audit redaction and truncation behavior.

Acceptance:

- Operators can inspect important submission and setup events without console access.
- Secrets and raw tokens never appear in audit UI or snapshots.

### 7. Expand Test Coverage

Current state:

- Integration tests cover public CFP, login email records, rate limiting, speaker draft/profile/submit flow, and organizer access.

Hardening work:

- Add model tests for all validations and associations.
- Add service tests for `AuditLog`, `EmailDeliveryService`, and `LoginLinkRateLimiter`.
- Add controller/request tests for organizer setup, publish/unpublish, proposal detail, and custom question handling.
- Add regression tests for 5-link proposal limit.

Acceptance:

- Critical Phase 1 behavior is covered below integration level.
- Future Phase 2 changes can rely on stable submission behavior.

### 8. Improve Organizer Setup Robustness

Current state:

- Organizer setup supports conference basics, CFP settings, fixed options, custom question creation, publish/unpublish.

Hardening work:

- Add setup checklist state.
- Block publish when required setup is missing.
- Prevent deleting/deactivating fixed options already used by proposals without clear handling.
- Add preview warnings for unpublished or closed CFP states.

Acceptance:

- Organizer cannot accidentally publish a malformed CFP.
- Setup state is understandable without reading docs.

### 9. Improve Proposal Link And Co-Speaker UX

Current state:

- Proposal links are entered through repeated fields.
- Co-speakers are entered through repeated fields.

Hardening work:

- Add add/remove controls with clear max-link feedback.
- Mark co-speaker email as optional or required explicitly.
- Add per-row validation feedback.
- Add ordering controls or deterministic display rules.

Acceptance:

- Speakers can manage links and co-speakers without blank-row confusion.
- The 5-link limit is visible before validation failure.

### 10. Accessibility And Responsive QA

Current state:

- App uses the IDSW visual system and responsive CSS.

Hardening work:

- Keyboard-test all forms and navigation.
- Add visible focus states.
- Check color contrast on dark blue sections and pill labels.
- Verify mobile layouts for public CFP, proposal editor, preview, organizer setup, and submissions table.
- Add meaningful labels/help text for custom question controls.

Acceptance:

- Core speaker and organizer flows are usable on mobile and keyboard-only navigation.
- No important text overlaps or clips at common viewport widths.

## P2 - Operational Polish

### 11. Add Audit And Data Maintenance Tasks

Hardening work:

- Add tasks for pruning expired login tokens.
- Add tasks for pruning/revoking expired sessions.
- Add task or documentation for SQLite backup checks.
- Add task for reporting email delivery failures.

Acceptance:

- Operators have clear maintenance entry points before staging.

### 12. Add Better Demo And Local Operator Guidance

Hardening work:

- Document seed accounts and simulated email lookup.
- Add a local "how to submit a proposal" walkthrough.
- Add organizer setup walkthrough.
- Document how to switch from simulated email to Mailgun.

Acceptance:

- A new operator can run the app locally, sign in, submit a proposal, and inspect email records without help.

### 13. Improve Empty States And Microcopy

Hardening work:

- Polish no-proposal, no-custom-question, and no-submission states.
- Improve CFP closed/not-yet-open copy.
- Add success copy after proposal submit that explains next steps.
- Clarify blind-review behavior in proposal editor and preview.

Acceptance:

- Speakers and organizers do not hit blank or ambiguous screens in the main Phase 1 flow.

## Suggested Work Order

1. Validation feedback and custom question management.
2. Token/session security tests and cleanup.
3. Email outbox/retry UI.
4. Audit visibility and audit tests.
5. Organizer publish checklist.
6. Model/service/request test expansion.
7. Accessibility and responsive QA.
8. Operator docs and maintenance tasks.

## Exit Criteria Before Phase 2

- All P0 items complete.
- P1 items either complete or explicitly deferred with owner and reason.
- Phase 1 tests cover critical model, service, and request behavior.
- Public CFP, speaker proposal flow, and organizer setup/submission flow pass manual mobile/desktop QA.
- Simulated email and audit event behavior are inspectable by an operator.
