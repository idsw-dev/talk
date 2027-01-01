# IDSW Talks Product Flows

Status: Phases 1 and 2 implemented, later phases planned
Last updated: 2026-08-13

This document describes the working submission flow, the planned review flow, the full event lifecycle, and the remaining build phases for IDSW Talks.

## Submission Flow

Phase 1 implements the end-to-end submission loop.

### Actors

- Speaker: signs in, completes profile, drafts, previews, and submits proposals.
- Organizer: configures CFP setup and monitors incoming proposals.
- System: sends sign-in and confirmation emails, records audit events, and enforces submission requirements.

### Flow

1. Organizer configures the conference.
   - Sets conference name, slug, dates, location, timezone, and contact email.
   - Sets CFP open/close dates, public intro, eligibility notes, and review process notes.
   - Configures tracks, session formats, audience levels, tags, and custom questions.
   - Publishes or unpublishes the CFP.

2. Speaker opens the public CFP page.
   - Sees conference identity, date/location, CFP deadline, tracks, formats, levels, and review process.
   - If the CFP is open, the speaker can start submission.
   - If signed out, the speaker is sent through passwordless login.

3. Speaker requests a sign-in link.
   - Enters email.
   - System rate limits repeated login-link requests by email/IP and broader bursts by IP.
   - System creates a single-use `login_token`.
   - System creates an `email_delivery` record.
   - In simulated mode, no external email is sent; the rendered body stores the sign-in URL.
   - Audit events capture login-link request and send.

4. Speaker consumes the sign-in link.
   - System validates the token digest.
   - System creates a database-backed `sessions` row.
   - Browser receives a signed session identifier.
   - System assigns the `speaker` role for the current conference.
   - Audit events capture successful or rejected token use.

5. Speaker starts drafting immediately.
   - If the speaker has no profile, a minimal profile placeholder is created.
   - Profile completion is not required before opening the proposal editor.
   - Speaker can manually save incomplete drafts.

6. Speaker edits proposal content.
   - Fixed fields: title, abstract, 160-character excerpt summary, format, track, level, tags, audience, key takeaways.
   - Format determines the session duration; proposals do not store a separate duration.
   - Supporting links: stored in `proposal_links`, capped at 5 per proposal, and hidden from reviewers while blind review is enabled.
   - Co-speakers: name, email, affiliation, bio.
   - Custom answers: short text, long text, URL, checkbox, single select, multi select.
   - Draft updates write audit events with snapshots.

7. Speaker previews the proposal.
   - Preview shows proposal content, speaker profile summary, co-speakers, supporting links, tags, and custom answers.
   - If required fields are missing, preview shows the missing requirements.

8. Speaker submits the proposal.
   - Final submission is blocked until required proposal fields are complete.
   - Final submission is blocked until speaker profile has name, bio, and location/timezone.
   - Proposal status changes from `draft` to `submitted`.
   - `submitted_at` is set.
   - Submitter receives a submission confirmation email record.
   - Co-speakers with email addresses receive separate confirmation email records.
   - The configured organizer notification address receives a new-submission email. Speaker name and email are redacted while blind review is enabled.

9. Speaker changes a submitted proposal.
   - Saving an edit sends an updated-submission email to the configured organizer notification address.
   - Retracting changes the status to `withdrawn`, removes unfinished reviewer records, preserves submitted review history, and sends a retraction email.
   - Audit events capture submission and email delivery states.

9. Organizer monitors submissions.
   - Organizer can filter by status, track, and format.
   - Organizer can open proposal detail.
   - Proposal detail shows full proposal content, speaker identity, co-speakers, links, tags, answers, and metadata.
   - Organizer views are role-protected.

### Current Implementation

- Public CFP: `PublicCfpsController`
- Passwordless login: `SessionsController`, `MagicLinksController`, `LoginToken`, `UserSession`
- Speaker workspace: `Speaker::DashboardController`, `Speaker::ProfilesController`, `Speaker::ProposalsController`
- Organizer setup/submissions: `Organizer::SetupController`, `Organizer::SubmissionsController`, `Organizer::ProposalsController`
- Email records: `EmailDeliveryService`, `EmailDelivery`, `EmailTemplate`
- Audit records: `AuditLog`, `AuditEvent`, separate audit SQLite database
- Local operations: [Local operator guide](local-operator-guide.md)

## Review Flow

The review flow is implemented in Phase 2. See [Phase 2 Review System](phase-two-review-system.md) for its authorization rules, data model, and verification coverage.

### Actors

- Organizer: configures the rubric, invites reviewers, reviews proposals, and monitors progress.
- Reviewer: reviews anonymized proposals, declares conflicts, scores against rubric criteria.
- Program lead: compares review outcomes and moves proposals toward shortlist.

### Planned Flow

1. Organizer configures review.
   - Defines rubric criteria such as relevance, originality, clarity, audience fit, and practical value.
   - Defines described rubric levels such as Strong, Good, Mixed, and Weak.
   - Configures whether reviewer comments are private or committee-visible.

2. Organizer invites reviewers.
   - Reviewer is added as a conference-scoped role.
   - System sends reviewer invitation through passwordless email.
   - Reviewer accepts by consuming a sign-in link.

3. System opens the shared review pool.
   - Every reviewer can review every submitted proposal.
   - Organizers can open the same reviewer perspective and submit reviews.
   - `reviewer_assignments` are created automatically to preserve one review and status per reviewer–proposal pair.

4. Reviewer sees a blind review queue.
   - Reviewer sees proposal title, abstract, excerpt summary, format with duration, track, level, tags, key takeaways, and reviewer-visible custom answers.
   - Reviewer does not see speaker profile, co-speakers, supporting links, organizer-only questions, or post-shortlist-only answers while blind review is enabled.
   - The UI warns if reviewer-visible fields may reveal identity.

5. Reviewer handles conflicts.
   - Reviewer can declare a conflict of interest.
   - Conflicted proposals remain visible in the review pool with a terminal conflicted status.

6. Reviewer submits rubric review.
   - Selects one described level per criterion.
   - Adds private notes.
   - Adds committee-visible comments where allowed.
   - Adds final recommendation: accept, lean accept, discuss, lean reject, reject.
   - Review becomes submitted and auditable.

7. Organizer monitors review progress.
   - Tracks assigned, in-progress, submitted, and conflicted reviews.
   - Filters by track, status, score distribution, recommendation, and reviewer completion.

8. Program lead compares proposals.
   - Uses aggregate rubric levels, recommendations, comments, and track coverage.
   - Moves proposals into shortlist when ready.
   - Speaker identity is revealed at shortlist.

### Implemented Data Objects

- `reviewer_assignments`
- `rubrics`
- `rubric_criteria`
- `rubric_levels`
- `reviews`
- `review_scores`
- Conflict-of-interest state

## Event Flow

The event flow describes the full lifecycle from CFP setup through schedule export. Phase 1 covers setup and submissions. Later phases complete review, decisions, confirmations, scheduling, and exports.

### Full Lifecycle

1. Create event.
   - Organizer creates one conference.
   - Organizer configures public identity, dates, location, contact, and timezone.

2. Open CFP.
   - Organizer configures CFP content and proposal structure.
   - Organizer previews public page.
   - Organizer publishes CFP.

3. Collect proposals.
   - Speakers sign in.
   - Speakers complete drafts.
   - Speakers submit proposals.
   - System sends confirmations and captures audit history.

4. Review proposals.
   - Organizer invites reviewers.
   - Organizer assigns proposals.
   - Reviewers score anonymized proposals.
   - Organizer tracks completion.

5. Shortlist proposals.
   - Program lead compares review outcomes.
   - Program lead moves candidates to shortlist.
   - Speaker identity is revealed for shortlisted proposals.

6. Decide program.
   - Program lead chooses accepted, waitlisted, and rejected proposals.
   - Organizer sends decision emails.
   - Accepted speakers are asked to confirm.

7. Confirm sessions.
   - Accepted speakers confirm or decline.
   - Declines can trigger waitlist promotion.
   - Confirmed accepted proposals become schedulable sessions.

8. Build schedule.
   - Organizer creates days, rooms, tracks, and time slots.
   - Organizer places confirmed sessions.
   - System checks speaker conflicts, room conflicts, duplicate placement, missing confirmations, and slot-duration mismatch.

9. Export and operate.
   - Export submissions, reviews, decisions, and schedule.
   - Archive audit history.
   - Prepare public event schedule or downstream publishing.

## Next Phases

### Phase 1 Completion Work

Phase 1 is implemented as a working vertical slice, but it still needs product hardening before real use. See [Phase 1 Hardening Inventory](phase-one-hardening.md) for the tracked inventory.

- Add richer empty states and validation messages.
- Tune rate-limit copy and thresholds after real usage.
- Add organizer management for editing or removing custom questions.
- Add email outbox and retry UI for failed deliveries.
- Add audit visibility for organizers or internal admins.
- Add model and service tests beyond the current integration coverage.
- Add more complete accessibility review and responsive QA.
- Decide whether to commit the Phase 1 implementation.

### Phase 2 - Review System (implemented)

Build the formal review workflow:

- Reviewer invitations and conference-scoped reviewer roles.
- Reviewer assignment model.
- Blind review queue.
- Rubric builder.
- Rubric review form.
- Conflict-of-interest handling.
- Review progress dashboard.
- Audit events for review actions.

### Phase 3 - Program Decisions And Communication

Build the decision workflow:

- Proposal comparison table.
- Shortlist workflow.
- Identity reveal after shortlist.
- Decision states: shortlisted, accepted, waitlisted, rejected.
- Decision email templates.
- Decision send preview.
- Email outbox, send history, and retry flow.
- Speaker confirmation flow for accepted talks.
- Waitlist promotion handling.

### Phase 4 - Schedule And Export

Build the schedule workflow:

- Conference days.
- Rooms.
- Time slots.
- Accepted session records.
- Schedule table.
- Conflict detection.
- Schedule export.
- CSV exports for submissions, reviews, decisions, and schedule.

### Phase 5 - Operational Readiness

Prepare for staging and production:

- Kamal deploy configuration.
- Persistent SQLite storage mount.
- Audit database deployment and migration path.
- Solid Queue worker role.
- Mailgun real delivery configuration.
- Backup and restore process for primary and audit databases.
- Monitoring and disk-space alerts.
- Error tracking.
- Security review for tokens, sessions, authorization, and audit redaction.
