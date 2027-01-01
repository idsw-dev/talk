# IDSW Talks Phase 1 Implementation Plan

Status: Draft with schema decisions applied
Last updated: 2026-05-31
Reference plan: [plan.md](plan.md)
Reference stories: [user-stories.md](user-stories.md)
Reference data model: [data-model.md](data-model.md)
Reference deployment: [deployment-plan.md](deployment-plan.md)

## Phase 1 Goal

Build the submissions-first prototype:

> Organizer configures and publishes a CFP -> speaker signs in with passwordless email -> speaker completes profile -> speaker drafts and manually saves proposal -> speaker adds co-speakers and custom answers -> speaker previews and submits -> submitter and co-speakers receive confirmation emails -> organizer sees submissions -> audit events capture the workflow.

## Accepted Technical Direction

- Rails monolith.
- SQLite.
- Separate audit SQLite database.
- Separate Solid Queue SQLite database.
- Hotwire/Turbo and Stimulus for focused interactions.
- Tailwind CSS.
- Active Job with Solid Queue.
- Action Mailer.
- Mailgun for real email delivery.
- Simulated email delivery for local/test environments.
- Database-backed sessions.
- VPS staging target deployed with Kamal to any suitable SSH-accessible VPS.
- SQLite files on persistent VPS storage.
- Conference-scoped `user_roles`.
- Co-speakers included in Phase 1.
- Co-speaker confirmation emails included in Phase 1.
- Supporting links stored in `proposal_links`, with at most 5 links per proposal.
- Full rendered email body snapshots stored from day one.
- Audit before/after snapshots for every update.
- Long text fields in audit snapshots are truncated.

## Milestone 0 - Rails App Foundation

Tasks:

- Create Rails app with SQLite.
- Add Tailwind CSS.
- Confirm Hotwire/Turbo and Stimulus are available.
- Configure Solid Queue.
- Configure test framework.
- Add basic app shell and navigation.
- Add health endpoint.

Acceptance:

- App boots locally.
- Database connects.
- Tests run.
- Tailwind builds.
- Health endpoint responds.

## Milestone 1 - Core Data Model

Tasks:

- Add primary database migrations for conferences and CFP settings.
- Add tracks, session formats, audience levels, and proposal tags.
- Add users and conference-scoped user_roles.
- Add speaker_profiles.
- Add proposals.
- Add proposal_taggings.
- Add co_speakers.
- Add custom_questions and custom_question_options.
- Add proposal_answers.
- Add email_templates and email_deliveries.
- Add separate audit database and audit_events migration.

Acceptance:

- Migrations run cleanly from empty database.
- Models define core associations.
- Core validations exist.
- `user_roles` are scoped to conference.
- Audit events can be written without UI.

## Milestone 2 - Passwordless Auth And Roles

Tasks:

- Add login_tokens table and model.
- Add database-backed sessions table and model.
- Build login request screen.
- Generate single-use hashed login tokens.
- Build magic link landing.
- Create user on first login if needed.
- Assign speaker role for active conference.
- Add organizer seed or admin bootstrap path.
- Add authorization helpers for organizer and speaker access.

Acceptance:

- Speaker can request and consume login link.
- Expired and reused tokens are rejected.
- Raw tokens are never stored.
- Browser session cookies reference database-backed session records.
- Sessions can be expired or revoked server-side.
- Speaker role is assigned through `user_roles`.
- Organizer screens reject non-organizer users.
- Login events are audited.

## Milestone 3 - Organizer Setup Checklist

Tasks:

- Build organizer setup dashboard.
- Add conference basics form.
- Add CFP settings form.
- Add track, format, level, duration, and tag setup.
- Add custom question setup.
- Add visibility controls for custom questions.
- Add publish/unpublish action.

Acceptance:

- Organizer can configure enough CFP data to publish.
- Publish is blocked when required setup is incomplete.
- Custom questions support short text, long text, single select, multi select, checkbox, and URL.
- Select questions require options.
- Reviewer-visible questions can show identity-leak warnings.
- Setup changes write audit events with snapshots.

## Milestone 4 - Public CFP Page

Tasks:

- Build public CFP route by conference slug.
- Render conference basics, deadline, tracks, formats, levels, and review notes.
- Add open, not-yet-open, and closed states.
- Add Submit proposal and Sign in actions.

Acceptance:

- Published/open CFP is visible publicly.
- Unpublished CFP is not available for submissions.
- Not-yet-open and closed states block submission.
- Signed-out users are routed to login.
- Signed-in users are routed to dashboard or proposal flow.

## Milestone 5 - Speaker Profile And Dashboard

Tasks:

- Build speaker dashboard.
- Build speaker profile form.
- Show proposal list with draft/submitted state.
- Add new proposal action.

Acceptance:

- Speaker can create and update profile.
- Speaker can see drafts and submitted proposals.
- Profile updates are audited with before/after snapshots.
- Speaker profile fields remain separate from reviewer-visible proposal content.

## Milestone 6 - Proposal Editor

Tasks:

- Build long-form proposal editor with section navigation.
- Add fixed fields.
- Add tags.
- Add supporting links through `proposal_links`.
- Add co-speaker editor.
- Render custom questions.
- Implement manual Save draft.
- Add unsaved-change indicator.
- Validate required fields only on submit.

Acceptance:

- Speaker can create and manually save proposal drafts.
- Required fields can be incomplete in drafts.
- Submit is blocked until required fields and answers are valid.
- URL fields validate URL shape.
- Supporting links are limited to 5 per proposal.
- Co-speakers can be added, edited, and removed.
- Draft saves are audited with before/after snapshots.

## Milestone 7 - Preview And Submit

Tasks:

- Build proposal preview.
- Prompt to save before preview if changes are unsaved.
- Add final submit action.
- Set proposal status and submitted timestamp.
- Block submit after CFP closes.

Acceptance:

- Speaker can review full proposal before submitting.
- Submit changes status from draft to submitted.
- Submitted timestamp is set.
- Submitted proposal appears in speaker dashboard.
- Submit action writes audit event with snapshots.

## Milestone 8 - Email Delivery

Tasks:

- Build email delivery abstraction.
- Implement simulated delivery mode.
- Implement Mailgun provider adapter.
- Add login link email.
- Add submitter confirmation email.
- Add separate co-speaker confirmation email template.
- Record email_deliveries for every attempted email.
- Store full rendered email body snapshots in `email_deliveries.body_snapshot`.
- Run email jobs through Active Job/Solid Queue.

Acceptance:

- `EMAIL_DELIVERY_MODE=simulate` records emails without network calls.
- `EMAIL_DELIVERY_MODE=real` sends through Mailgun.
- Mailgun response metadata is stored.
- Full rendered email body snapshot is stored for each attempted email.
- Email failures do not roll back proposal submission.
- Email delivery events are audited.

## Milestone 9 - Organizer Submissions

Tasks:

- Build submissions table.
- Add status, track, and format filters.
- Build proposal detail page.
- Show speaker profile and co-speakers to organizers.
- Show custom answers and metadata.

Acceptance:

- Organizer can view submitted proposals.
- Organizer can inspect full proposal details.
- Organizer can see co-speaker details.
- Organizer access is role-protected.
- Important organizer views or status changes are audited as defined.

## Milestone 10 - VPS Staging Deployment

Tasks:

- Provision an SSH-accessible VPS.
- Prepare VPS.
- Configure Kamal deployment.
- Configure production/staging secrets.
- Configure SQLite persistent storage.
- Configure primary, audit, and queue databases.
- Configure web and worker processes.
- Configure `EMAIL_DELIVERY_MODE=simulate` first.
- Configure Mailgun credentials when ready.
- Deploy staging.

Acceptance:

- Staging app boots on VPS.
- Health endpoint responds.
- Web and worker processes run.
- Primary, audit, and queue migrations run.
- Simulated email delivery works in staging.
- Mailgun can be enabled via environment switch.

## Milestone 11 - Hardening

Tasks:

- Add rate limiting for login link requests.
- Add tests for critical submission flow.
- Add tests for authorization.
- Add tests for audit events.
- Add tests for email delivery modes.
- Add basic error handling and empty states.
- Add seed data for demo conference.

Acceptance:

- End-to-end submission flow is covered.
- Organizer-only screens are protected.
- Login token security cases are covered.
- Audit events are written for required actions.
- Email delivery modes are tested.

## Suggested Build Order

1. Rails foundation.
2. Data model migrations.
3. Audit infrastructure.
4. Passwordless auth and roles.
5. Organizer setup.
6. Public CFP page.
7. Speaker profile and dashboard.
8. Proposal editor.
9. Preview and submit.
10. Email delivery.
11. Organizer submissions.
12. VPS staging.
13. Hardening.

Reason:

- Audit should land early because later features depend on it.
- Auth and roles are required before real organizer/speaker screens.
- Organizer setup must exist before a meaningful public CFP page.
- Email can be implemented after submit flow exists, but before staging is considered complete.

## Phase 1 Definition Of Done

- Organizer can configure and publish one CFP.
- Speaker can sign in with passwordless email.
- Speaker can complete profile.
- Speaker can create, save, preview, and submit proposal.
- Speaker can add co-speakers.
- Submitter and co-speakers receive confirmation email records.
- Real Mailgun delivery works behind environment switch.
- Organizer can view submissions.
- Conference-scoped roles protect access.
- Audit events capture every important action and every update snapshot.
- App can deploy to VPS staging.

## Open Implementation Questions

1. Later: which OS image should the VPS use?
2. Later: should the next step be app scaffolding or another planning artifact?

Selected Phase 1 implementation decisions:

- Long text audit snapshots truncate at 4,000 characters.
- Speakers can draft immediately, but final submission requires a complete speaker profile.
