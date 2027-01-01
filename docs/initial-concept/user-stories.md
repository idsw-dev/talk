# IDSW Talks Phase 1 User Stories And Acceptance Criteria

Status: Draft with schema decisions applied
Last updated: 2026-05-31
Reference plan: [plan.md](plan.md)
Reference wireframes: [wireframe-notes.md](wireframe-notes.md)
Reference data model: [data-model.md](data-model.md)

## Scope

These stories cover Phase 1: CFP setup and submissions.

Included:

- Public CFP page.
- Passwordless email login.
- Database-backed sessions.
- Speaker profile with conference basics.
- Proposal drafting, manual saving, preview, and submission.
- Co-speakers.
- Fixed CFP fields plus custom questions.
- Organizer setup checklist.
- Organizer submission dashboard and proposal detail.
- Mailgun-backed real email delivery plus simulated delivery.
- Append-only audit events.
- Conference-scoped `user_roles` based authorization.

Excluded:

- Reviewer assignment.
- Rubric reviews.
- Shortlisting.
- Decisions.
- Speaker confirmation for accepted talks.
- Schedule table.
- File uploads.
- Advanced branding.

## Actors

- Speaker: submits proposals.
- Organizer: configures CFP and monitors submissions.
- System: sends emails, validates tokens, records audit events.

Future actors:

- Reviewer.
- Program lead.

## Epic 1 - Public CFP Discovery

### US-001 - View Public CFP Page

As a speaker, I want to view the public CFP page so I can understand whether I should submit a proposal.

Acceptance criteria:

- Given the CFP is published and open, when I visit the public CFP URL, then I see conference name, dates, location, CFP deadline, tracks, formats, levels, and submission call to action.
- Given blind review is enabled, when I view the page, then I see a plain-language explanation of what is hidden from reviewers and when identity is revealed.
- Given the CFP is not yet open, when I visit the page, then I see the open date and cannot submit yet.
- Given the CFP is closed, when I visit the page, then I see the closed state and cannot start a new submission.

### US-002 - Start Submission From Public CFP

As a speaker, I want to start submission from the CFP page so I can move directly into the proposal flow.

Acceptance criteria:

- Given I am signed out, when I choose Submit proposal, then I am taken to passwordless login.
- Given I am signed in, when I choose Submit proposal, then I am taken to the speaker dashboard or proposal editor.
- Given the CFP is closed, when I choose Submit proposal, then the action is disabled or replaced by a closed message.

## Epic 2 - Passwordless Login

### US-003 - Request Login Link

As a speaker, I want to request a login link by email so I can access my account without a password.

Acceptance criteria:

- Given I enter a valid email, when I submit the login form, then the system creates a single-use login token.
- Given simulated email mode is enabled, when the login token is created, then an `email_deliveries` record is created without calling Mailgun.
- Given real email mode is enabled, when the login token is created, then Mailgun is used through the email provider adapter.
- Given the login link is requested, then audit events are recorded for login link request and send attempt.
- Given the email is invalid, when I submit the form, then I see validation feedback and no token is created.

### US-004 - Consume Login Link

As a speaker, I want to open the login link so I can start or resume my submission.

Acceptance criteria:

- Given a valid unused token, when I open the magic link, then a session is created and the token is marked used.
- Given the token is expired, when I open the magic link, then I see an expired-link message.
- Given the token was already used, when I open the magic link again, then I see an invalid-link message.
- Given login succeeds, then a session audit event is recorded.
- Given login fails, then a rejected token audit event is recorded without exposing token details.

## Epic 3 - Speaker Profile

### US-005 - Complete Speaker Profile

As a speaker, I want to complete a basic profile so organizers can contact and identify me after blind review ends.

Acceptance criteria:

- Given I am signed in, when I open my profile, then I can edit name, bio, job title, affiliation, location, timezone, website, social URL, and organizer notes.
- Given I save valid profile data, then the profile is persisted and an audit event is recorded.
- Given I have not completed my profile, then I can still start drafting a proposal.
- Given required profile fields are missing, when I try to submit a proposal, then I am prompted to complete them.
- Given blind review is active, reviewer-facing views do not expose profile data before shortlist.

## Epic 4 - Proposal Drafting

### US-006 - Create Proposal Draft

As a speaker, I want to create a proposal draft so I can work before submitting.

Acceptance criteria:

- Given I am signed in and the CFP is open, when I start a new proposal, then a draft proposal is created.
- Given the draft is created, then an audit event is recorded.
- Given I already have drafts or submissions, when I open the speaker dashboard, then I can see them with status and last saved timestamp.

### US-007 - Manually Save Draft

As a speaker, I want to manually save my proposal so I control when changes are persisted.

Acceptance criteria:

- Given I edit the proposal form, then the UI shows an unsaved changes state.
- Given I choose Save draft, then changes are persisted and the last saved timestamp updates.
- Given save succeeds, then an audit event is recorded.
- Given save fails, then I see an error and my unsaved content remains visible.
- Given required fields are incomplete, then I can still save a draft.

### US-008 - Complete Fixed Proposal Fields

As a speaker, I want to fill in standard proposal fields so organizers receive structured submissions.

Acceptance criteria:

- Given I edit a proposal, then I can fill title, abstract, format, track, level, duration, tags, audience, key takeaways, supporting links, and co-speakers.
- Given I submit a proposal, then required fixed fields must be valid.
- Given supporting links are entered, then URL format is validated and no more than 5 links can be attached.
- Given I choose track, format, level, or tags, then only active organizer-configured options are available.

### US-009 - Answer Custom Questions

As a speaker, I want to answer custom questions so organizers can collect event-specific information.

Acceptance criteria:

- Given the organizer configured short text, long text, single select, multi select, checkbox, or URL questions, then each renders with the correct input control.
- Given a required custom question is unanswered, when I try to submit, then submission is blocked with field-specific feedback.
- Given a URL custom question is answered, then URL format is validated.
- Given a select question is answered, then selected options must belong to that question.
- Given I save a draft, then custom answers are persisted.

## Epic 5 - Co-Speakers

### US-010 - Add Co-Speakers

As a speaker, I want to add co-speakers so joint talks can be submitted accurately.

Acceptance criteria:

- Given I am editing a proposal, then I can add one or more co-speakers.
- Given I add a co-speaker, then I can provide name, email, bio, and affiliation.
- Given a co-speaker email is entered, then email format is validated.
- Given blind review is active, co-speaker identity is hidden from reviewers before shortlist.
- Given I save or submit the proposal, then co-speaker data is persisted with the proposal.

Decision:

- Co-speakers receive their own confirmation email in Phase 1 through a separate template/copy path.

## Epic 6 - Preview And Submit

### US-011 - Preview Proposal

As a speaker, I want to preview my proposal so I can review it before submission.

Acceptance criteria:

- Given I have saved my latest changes, when I open preview, then I see fixed fields, custom answers, profile summary, and co-speakers.
- Given I have unsaved changes, when I open preview, then I am prompted to save first.
- Given required fields are missing, then preview can show missing sections but submit remains blocked.

### US-012 - Submit Proposal

As a speaker, I want to submit my proposal so it enters the CFP.

Acceptance criteria:

- Given all required fields are valid and the CFP is open, when I submit, then proposal status changes from `draft` to `submitted`.
- Given the proposal is submitted, then `submitted_at` is set.
- Given submission succeeds, then a submission audit event is recorded.
- Given submission succeeds, then a confirmation email delivery is created.
- Given submission succeeds and co-speakers have email addresses, then co-speaker confirmation email deliveries are created.
- Given the CFP closed before submission, then submission is blocked and the speaker sees a closed-CFP message.

## Epic 7 - Organizer Setup

### US-013 - Complete Setup Checklist

As an organizer, I want a setup checklist so I know what must be configured before publishing the CFP.

Acceptance criteria:

- Given I open setup, then I see checklist items for conference basics, CFP dates, tracks/formats/levels, questions, preview, and publish.
- Given a section is complete, then the checklist reflects completion.
- Given required setup is incomplete, then publish is blocked.
- Given I change setup fields, then audit events are recorded.

### US-014 - Configure Conference And CFP

As an organizer, I want to configure conference and CFP basics so the public page is accurate.

Acceptance criteria:

- Given I edit conference basics, then I can set name, slug, description, dates, location, timezone, and contact email.
- Given I edit CFP settings, then I can set open date, close date, edit deadline, public intro, eligibility notes, and review process notes.
- Given close date is before open date, then validation prevents saving.
- Given settings are saved, then audit events are recorded.

### US-015 - Configure Fixed Field Options

As an organizer, I want to configure tracks, formats, levels, durations, and tags so proposals are structured.

Acceptance criteria:

- Given I add an option, then it appears in the speaker proposal form.
- Given I deactivate an option, then it no longer appears for new proposals.
- Given an option is already used by a proposal, then deleting it is blocked or converted to deactivation.
- Given options are reordered, then speaker forms reflect the new order.

### US-016 - Configure Custom Questions

As an organizer, I want to add custom questions so I can collect event-specific information.

Acceptance criteria:

- Given I create a custom question, then I can choose type, label, help text, required state, visibility, and options where applicable.
- Given the type is single select or multi select, then at least one option is required before publishing.
- Given a reviewer-visible question may reveal identity, then the UI shows a blind-review warning.
- Given a question is changed, then an audit event is recorded.

### US-017 - Publish And Unpublish CFP

As an organizer, I want to publish or unpublish the CFP so I control when submissions are available.

Acceptance criteria:

- Given setup is complete, when I publish, then the public CFP page becomes available.
- Given the CFP is published, when I unpublish, then the public page is no longer available for submissions.
- Given publish state changes, then audit events are recorded.

## Epic 8 - Organizer Submission Monitoring

### US-018 - View Submissions Table

As an organizer, I want to view incoming submissions so I can monitor CFP activity.

Acceptance criteria:

- Given proposals exist, when I open submissions, then I see title, speaker, status, track, format, submitted at, and last updated.
- Given no proposals exist, then I see an empty state.
- Given I filter by status, track, or format, then the table updates.
- Given I open a row, then I see proposal detail.

### US-019 - View Proposal Detail

As an organizer, I want to inspect proposal detail so I can verify submissions.

Acceptance criteria:

- Given I open proposal detail, then I see proposal fields, custom answers, speaker profile, co-speakers, and submission metadata.
- Given the proposal has supporting links, then links are displayed safely.
- Given the proposal is withdrawn, then the detail page shows withdrawn state.
- Given I change internal status where allowed, then an audit event is recorded.

## Epic 9 - Email Delivery

### US-020 - Send Submission Confirmation

As the system, I want to send a confirmation email after submission so speakers know their proposal was received.

Acceptance criteria:

- Given `EMAIL_DELIVERY_MODE=simulate`, when a confirmation is sent, then no network call is made and an `email_deliveries` record is marked simulated.
- Given `EMAIL_DELIVERY_MODE=real`, when a confirmation is sent, then Mailgun is called through `MailgunEmailProvider`.
- Given Mailgun accepts the message, then provider response metadata is recorded.
- Given Mailgun returns an error, then the delivery is marked failed and an audit event is recorded.

### US-021 - Send Co-Speaker Confirmation

As the system, I want to send co-speaker confirmation emails so co-speakers know they were included on a submitted proposal.

Acceptance criteria:

- Given a submitted proposal has co-speakers with email addresses, then each co-speaker receives a confirmation email delivery.
- Given co-speaker confirmation is sent, then the `co_speaker_submission_confirmation` template is used.
- Given simulated email mode is enabled, then co-speaker deliveries are recorded without calling Mailgun.
- Given real email mode is enabled, then co-speaker deliveries are sent through Mailgun.
- Given a co-speaker email fails, then the failure is recorded without rolling back the submitted proposal.

### US-022 - Record Email Delivery State

As an organizer, I need delivery records to exist so failed communication can be diagnosed later.

Acceptance criteria:

- Given any app email is attempted, then an `email_deliveries` record is created.
- Given email body is rendered, then the full rendered body snapshot is stored from day one.
- Given delivery status changes, then status timestamps are updated.
- Given delivery fails, then error message and provider metadata are retained.

## Epic 10 - Authorization And Roles

### US-023 - Assign Roles Through user_roles

As an organizer, I want users to have explicit roles so access is controlled cleanly.

Acceptance criteria:

- Given a user signs in as a speaker, then the user has a `speaker` role for the active conference.
- Given an organizer account exists, then the user has an `organizer` role for the active conference.
- Given a user has no organizer role, then they cannot access organizer setup or submissions.
- Given a user has multiple roles, then the app authorizes based on assigned roles.
- Given a user has a role for another conference, then it does not grant access to the active conference unless separately assigned.

## Epic 11 - Audit Events

### US-024 - Capture Important Audit Events

As an organizer, I need important events recorded so the CFP process is traceable.

Acceptance criteria:

- Given a login link is requested, sent, consumed, or rejected, then an audit event is recorded.
- Given a speaker profile is created or updated, then an audit event is recorded.
- Given a proposal draft is created, updated, submitted, or withdrawn, then an audit event is recorded.
- Given organizer settings or custom questions change, then an audit event is recorded.
- Given an email delivery is created, sent, or failed, then an audit event is recorded.
- Given an audit event is written, then it includes actor, action, target, timestamp, request/session identifier where available, and metadata.
- Given an update action occurs, then the audit event stores before and after snapshots.
- Given a snapshot includes long text fields, then those fields are truncated before storage.
- Given snapshots contain secrets or raw login tokens, then those values are redacted before storage.

## Phase 1 Completion Criteria

Phase 1 is complete when:

- Organizer can configure and publish a CFP.
- Speaker can sign in with passwordless email.
- Speaker can complete a basic profile.
- Speaker can create, manually save, preview, and submit a proposal.
- Speaker can add co-speakers.
- Speaker receives a submission confirmation through simulated or Mailgun-backed delivery.
- Organizer can see submissions and proposal details.
- Important actions are captured as audit events.
- Role-based access protects organizer screens.
