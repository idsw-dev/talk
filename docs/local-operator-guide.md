# IDSW Talks Local Operator Guide

Status: Phase 1 operations and privileged-authentication bootstrap guide
Last updated: 2026-08-13

This guide covers the local workflows an operator needs for the Phase 1 CFP submission system.

## Run Locally

```sh
bin/rails db:prepare
bin/rails db:seed
bin/rails server
```

Open `http://localhost:3000`. WebAuthn credentials bind to the hostname, so use the same hostname for enrollment and verification.

## Seed Account

- Organizer email: `organizer@example.com` unless `ORGANIZER_EMAIL` is set before seeding.
- Speakers are created automatically when they request a sign-in link.

## Simulated Email Lookup

Development and test use simulated email delivery unless `EMAIL_DELIVERY_MODE=real`.

1. Request a sign-in link from `/session/new`.
2. Open Rails console.
3. Run:

```ruby
EmailDelivery.recent.first.body_snapshot
```

The body contains the local sign-in URL. Organizer-facing delivery records are available at `/organizer/email_deliveries`.

## Submit A Proposal Locally

1. Open the public CFP page from the header.
2. Request a sign-in link with any speaker email.
3. Open the simulated sign-in URL from `EmailDelivery.recent.first.body_snapshot`.
4. Create a proposal from the speaker dashboard.
5. Save drafts as needed.
6. Complete the speaker profile when final submission is blocked.
7. Preview and submit the proposal.

## Organizer Setup Walkthrough

1. Sign in as the organizer seed account.
2. Enroll and verify a passkey using the bootstrap procedure below.
3. Open `/organizer/setup`.
4. Confirm the publish checklist is complete.
5. Configure tracks, formats, audience levels, tags, and custom questions.
6. Publish the CFP.
7. Monitor submissions at `/organizer/submissions`.
8. Inspect email delivery at `/organizer/email_deliveries`.
9. Inspect audit events at `/organizer/audit_events`.

## Bootstrap An Existing Organizer Passkey

First sign in with the organizer's magic link in the browser that will enroll the passkey. Then open Rails console and issue a 30-minute, single-use link:

```ruby
user = User.find_by!(email: "organizer@example.com")
raw_token, = PasskeyEnrollmentLink.issue!(user: user, purpose: "bootstrap")
Rails.application.routes.url_helpers.passkey_enrollment_url(
  raw_token,
  host: ENV.fetch("APP_HOST", "localhost:3000"),
  protocol: Rails.env.production? ? "https" : "http"
)
```

Open the returned URL in the signed-in browser and enroll a passkey. Enrollment immediately elevates that one database session. Other sessions must verify the new passkey separately.

Bootstrap the first conference owner separately after that organizer has enrolled a passkey:

```ruby
user = User.find_by!(email: "organizer@example.com")
user.ensure_role!(:owner, Conference.current)
```

All later organizer and program-lead invitations, owner promotions, role removals, and global session revocations belong in the owner UI at `/organizer/privileged_memberships`. Lost-all-passkeys recovery remains console-only:

```ruby
raw_token, = PasskeyRecovery.start!(user: user, conference: Conference.current)
Rails.application.routes.url_helpers.passkey_enrollment_url(
  raw_token,
  host: ENV.fetch("APP_HOST", "localhost:3000"),
  protocol: Rails.env.production? ? "https" : "http"
)
```

Production must set `WEBAUTHN_ORIGIN` to the exact public origin, such as `https://talks.example.org`. Set `WEBAUTHN_RP_ID` only when credentials must bind to a registrable parent domain instead of the origin hostname.

## Maintenance Tasks

```sh
bin/rails phase_one:maintenance:prune_login_tokens
bin/rails phase_one:maintenance:prune_sessions
bin/rails phase_one:maintenance:report_email_failures
bin/rails phase_one:maintenance:check_sqlite_databases
```

Set `KEEP_DAYS` or `SINCE_DAYS` to adjust cleanup and reporting windows.

## Review Operations

1. Enroll and verify an organizer passkey.
2. Configure the active rubric at `/organizer/rubric/edit`.
3. Set the organizer notification email under Conference basics at `/organizer/setup/edit` to receive proposal notices and final speaker invitation responses.
4. Add reviewers at `/organizer/reviewers`; each addition queues a magic-link invitation.
5. Reviewers and passkey-verified organizers open `/reviewer/queue`; every submitted proposal appears automatically.
6. Monitor conflicts, recommendations, scores, and completion at `/organizer/review_progress`.
7. Owners manage organizer and program-lead invitations, owner promotion, role removal, and global session revocation at `/organizer/privileged_memberships`.
8. Compare outcomes at `/program_lead/comparison`. Shortlist and identity reveal require separate fresh passkey checks.

## Resend

Set these variables in a private environment before you start the app. Use a sender address from a domain that Resend has verified.

```sh
EMAIL_DELIVERY_MODE=real
EMAIL_PROVIDER=resend
RESEND_API_KEY=...
DEFAULT_FROM_EMAIL=organizers@example.com
```

Failed provider responses are recorded in `email_deliveries` and can be retried from the organizer outbox.
