# IDSW Talks Project Plan

Status: Step 14 - Phase 1 schema decisions closed
Last updated: 2026-05-31

## Current Review Focus

The direction is now accepted:

- Both-sided IDSW Talks app, organizer-first.
- First target: conferences.
- Main pain: the full CFP lifecycle, from collection through scheduling.
- Review style: formal scoring.
- AI scope: clean workflow app first, no AI dependency in the first version.

The Phase 1 wireframe notes are drafted in [wireframe-notes.md](wireframe-notes.md).
The technical stack recommendation is drafted in [technical-stack.md](technical-stack.md).
The initial data model is drafted in [data-model.md](data-model.md).
The deployment plan is drafted in [deployment-plan.md](deployment-plan.md).

The revised SQLite schema draft is accepted as the Phase 1 starting point.

Current open decisions:

- Deployment operations details are deferred.
- App scaffolding timing is deferred.

## Working Rules

- Keep this as a product plan until the direction is accepted.
- Do not jump into implementation details until the core users and workflows are clear.
- Prefer a small, complete workflow over a broad app with shallow features.
- Track decisions explicitly so the app scope does not drift.

## Step 1 Decision - Accepted 2026-05-16

User-selected direction:

- Primary user: both sides, organizer-first.
- Event type: conferences.
- Main pain: collecting submissions, reviewing fairly, deciding the program, communicating with speakers, and scheduling.
- Review style: formal scoring.
- AI scope: clean workflow app first.

Implication:

> This should be a conference CFP operating system, not just a submission form and not yet an AI-assisted proposal tool.

The product should make the end-to-end conference CFP loop reliable:

> Open CFP -> collect proposals -> review formally -> decide program -> notify speakers -> confirm talks -> place accepted talks into a schedule.

## Step 2 Decision - Accepted 2026-05-16

User-selected constraints:

- Conference scope: one conference at a time.
- Speaker access: required speaker accounts.
- Scoring model: rubric levels with descriptions.
- Review visibility: blind.
- Schedule UI: structured table with conflict detection.

Implication:

> V1 should optimize for one serious conference CFP, not a multi-event SaaS dashboard.

The app should have clear role-specific workspaces:

- Organizers manage configuration, submissions, reviewers, decisions, communications, and scheduling.
- Speakers manage their account, profile, proposals, decisions, and confirmations.
- Reviewers evaluate anonymized proposals through a descriptive rubric.
- Program leads compare review outcomes and build the accepted program.

## Step 3 Decision - Accepted 2026-05-16

User-selected product rules:

- Authentication: passwordless email links.
- Proposal form: fixed CFP fields plus custom questions.
- Rubric configuration: organizer-defined levels.
- Email mode: send directly from the app.
- Identity reveal: at shortlist.

Implication:

> V1 should feel like a complete conference CFP workflow, with direct operational control over accounts, submissions, reviews, decisions, email, and scheduling.

These decisions make the product more opinionated:

- Account access should be low-friction but still tied to persistent speaker profiles.
- Proposal forms should keep a strong default conference structure while allowing organizers to collect event-specific answers.
- Rubrics should be configurable enough for different committees without becoming a generic survey builder.
- Email sending is a core workflow, not a later export feature.
- Blind review ends at shortlist, because program composition needs speaker context before final decisions.

## Step 4 Decision - Accepted 2026-05-16

User-selected prototype boundaries:

- First prototype: submissions.
- Polish focus: public CFP and speaker flow.
- Custom question types: short text, long text, single select, multi select, checkbox, and URL.
- Email sender: managed/default sender.
- Audit level: full audit trail from day one.

Implication:

> The first prototype should prove that a speaker can discover the CFP, sign in, complete a polished proposal flow, submit confidently, and leave organizers with trustworthy records.

The organizer side still needs enough setup and monitoring to make submissions real:

- Configure CFP basics.
- Configure fixed fields and custom questions.
- Publish the CFP page.
- View incoming submissions.
- See audit history.
- Send system emails through the managed/default sender.

## Step 5 Decision - Accepted 2026-05-16

User-selected next artifact and prototype behavior:

- Next artifact: wireframe notes.
- Setup scope: include organizer setup screens.
- Audit UI: capture data first, expose later.
- Branding: advanced branding later.
- Autosave: manual save is enough.

Implication:

> The first prototype should include the screens needed to configure and run submissions, but it should avoid expensive product-surface expansion such as advanced branding or visible audit tooling.

The wireframe should optimize for:

- A polished public CFP page and speaker proposal flow.
- Practical organizer setup screens.
- Clear save, preview, submit, and publish actions.
- Manual draft saving with visible saved/unsaved states.
- Audit events captured behind the scenes.

## Step 6 Decision - Accepted 2026-05-16

User-selected technical planning inputs:

- Next artifact: technical stack recommendation.
- Email prototype: both simulated and real delivery via environment switch.
- Speaker profile depth: conference basics only.
- Organizer setup pattern: checklist dashboard.
- Proposal editor layout: long form with section navigation.

Implication:

> The stack should support a pragmatic form-heavy workflow app, fast server-rendered iteration, direct email sending, auditability, and simple deployment without creating separate frontend/backend complexity too early.

The recommended stack is documented in [technical-stack.md](technical-stack.md).

## Step 7 Decision - Accepted 2026-05-16

User-selected stack and next artifacts:

- Stack decision: accept Rails monolith.
- Email provider: other, provider name still needed.
- Next artifact: initial data model.
- Deployment timing: plan deployment now.
- Audit schema: include audit schema.

Implication:

> The planning now moves from product shape into build readiness: data model, audit schema, deployment path, email provider selection, and implementation sequence.

New artifacts:

- [data-model.md](data-model.md)
- [deployment-plan.md](deployment-plan.md)

## Step 8 Decision - Accepted 2026-05-16

User-selected build-readiness details:

- Email provider: Mailgun.
- Staging target: other, provider name still needed.
- Next artifact: user stories and acceptance criteria.
- Co-speakers: include in Phase 1.
- Roles model: start with `user_roles` table.

Implication:

> Phase 1 now needs a real user-story backlog around the submissions flow, plus implementation-ready decisions for role assignment, co-speaker handling, Mailgun email delivery, and audit coverage.

New artifact:

- [user-stories.md](user-stories.md)

## Step 9 Decision - Accepted 2026-05-16

User-selected implementation details:

- Staging target: VPS.
- Next artifact: Phase 1 implementation plan.
- Co-speaker email: email co-speakers too.
- Role scope: conference-scoped roles.
- Audit snapshots: every update.

Implication:

> Phase 1 should now be planned as a deployable Rails workflow on a VPS, with Mailgun-backed email, conference-scoped authorization, co-speaker notifications, and audit snapshots from the start.

New artifact:

- [implementation-plan.md](implementation-plan.md)

## Step 10 Decision - Accepted 2026-05-16

User-selected schema and deployment details:

- VPS provider: irrelevant, because Kamal can deploy to any suitable SSH-accessible VPS.
- Staging database: SQLite on the VPS.
- Next artifact: Rails migrations/schema draft.
- Co-speaker email template: separate co-speaker template.
- Audit text storage: truncate long text fields.
- Inquiry preference: include a free-text feedback field in future structured inquiries.

Implication:

> The deployment plan should be Kamal-first and VPS-provider-neutral. The schema should assume SQLite files on persistent VPS storage, a separate audit database, separate co-speaker email templates, and audit snapshots that avoid storing unbounded long text.

New artifact:

- [schema-draft.md](schema-draft.md)

## Step 11 Decision - Accepted 2026-05-16

User-selected reset:

- Use SQLite for this app instead of PostgreSQL.
- Put audit data in a separate database.
- Keep the audit database documented on its own page.

Implication:

> PostgreSQL is no longer the target. The current build plan is Rails + SQLite with a primary SQLite database, separate audit SQLite database, separate Solid Queue SQLite database, and Kamal deployment to any suitable SSH-accessible VPS.

New artifact:

- [audit-database.md](audit-database.md)

## Step 12 Decisions - Accepted 2026-05-31

User-selected build-readiness decisions:

- Accept the revised Rails/SQLite schema draft as the Phase 1 starting point.
- Store supporting links in a separate `proposal_links` table.
- Limit supporting links to a maximum of 5 links per proposal.
- Store full rendered `email_deliveries.body_snapshot` values from day one.
- Add database-backed sessions.
- Keep a separate co-speaker confirmation email template and copy path.
- Defer deployment operations decisions.
- Defer the app scaffolding versus further planning decision.

Implication:

> Phase 1 can move forward from the accepted SQLite schema, but two product/implementation choices still need explicit answers before the schema and UX are fully closed: audit truncation length and speaker profile timing.

## Step 13 Decisions - Accepted 2026-05-31

User-selected final Phase 1 schema and flow decisions:

- Audit snapshot truncation limit: 4,000 characters per long text field.
- Speaker profile timing: speakers can start drafting immediately.
- Final submission is blocked until required speaker profile fields are complete.

Implication:

> Proposal drafting should stay low-friction, but the final submitted record must include enough speaker profile data for organizer contact and post-shortlist identity reveal.

## Product Framing

A IDSW Talks app helps a community, meetup, or conference collect talk proposals, review them, choose a program, and communicate outcomes.

The product can lean in different directions:

| Direction | Main User | Promise | Risk |
| --- | --- | --- | --- |
| Organizer-first CFP manager | Event organizers | Run submissions, reviews, decisions, and speaker communication in one place. | Can become an admin-heavy CRUD app unless review and decision workflows are strong. |
| Speaker-first proposal workspace | Speakers | Draft, reuse, submit, and track proposals across events. | Harder to justify unless it supports many external CFP destinations. |
| Community review platform | Reviewers and program committees | Make review quality, fairness, and decisions easier to coordinate. | Review workflows can become complex quickly. |
| Lightweight CFP form builder | Small event hosts | Launch a CFP page quickly without building custom forms. | Competes with generic form tools unless event-specific workflows are clear. |

## Candidate Users

- Organizer: creates events, opens CFPs, configures questions, tracks submissions, and sends decisions.
- Speaker: submits proposals, edits drafts, receives questions, and tracks status.
- Reviewer: scores, comments, flags conflicts, and recommends decisions.
- Program lead: compares finalists, builds the schedule, and resolves tradeoffs.

## Core Objects

- Event: the conference, meetup, workshop series, or internal event.
- CFP: the submission window and rules for one event.
- Proposal: title, abstract, format, level, tags, speaker info, and optional supporting links.
- Speaker profile: bio, contact, social links, previous talks, and accessibility or travel notes.
- Rubric: criteria and described levels used to evaluate proposals.
- Review: rubric level selections, comments, recommendation, confidence, and conflict-of-interest state.
- Decision: accepted, waitlisted, rejected, needs changes, or withdrawn.
- Program slot: accepted proposal mapped into a schedule, track, room, or time block.

## Feature Candidates

### Submission Setup

- Create an event and CFP.
- Configure CFP dates, timezone, visibility, and eligibility rules.
- Build proposal form fields.
- Define tracks, formats, audience levels, and topic tags.
- Publish a public CFP page.

### Speaker Experience

- Start a proposal draft.
- Save drafts before submission.
- Submit one or more proposals.
- Reuse speaker profile across proposals.
- Edit before CFP closes.
- Receive organizer questions or change requests.
- Track status after submission.

### Review Workflow

- Assign reviewers manually or automatically.
- Hide speaker identity for blind review, if needed.
- Let reviewers score proposals against criteria.
- Support private reviewer notes and shared committee comments.
- Flag conflicts of interest.
- Compare proposals by track, score, tags, and review progress.

### Decision Workflow

- Move proposals through review, shortlist, accepted, waitlisted, rejected, and withdrawn states.
- Bulk send decisions with editable templates.
- Request speaker confirmation after acceptance.
- Track confirmed, declined, and pending responses.
- Export accepted talks for schedule planning.

### Program Planning

- Convert accepted proposals into sessions.
- Assign tracks, rooms, and time slots.
- Detect speaker scheduling conflicts.
- Export schedule data.

### Communication

- Confirmation emails after submission.
- Reminder emails before CFP closes.
- Reviewer assignment reminders.
- Acceptance, rejection, waitlist, and confirmation emails.
- Organizer-to-speaker message threads tied to a proposal.

### Reporting

- Submission counts over time.
- Review completion status.
- Proposal distribution by topic, format, level, and speaker geography if collected.
- Acceptance rate by track.
- Export CSV for archival or external tools.

## Core Flows

### Organizer Creates CFP

1. Organizer creates an event.
2. Organizer configures CFP dates and public copy.
3. Organizer selects proposal fields, tracks, formats, and review criteria.
4. Organizer previews the public submission page.
5. Organizer opens the CFP and shares the public link.

### Speaker Submits Proposal

1. Speaker opens the public CFP page.
2. Speaker creates or updates their speaker profile.
3. Speaker drafts a proposal.
4. Speaker reviews eligibility, format, and required fields.
5. Speaker submits the proposal.
6. Speaker receives confirmation and can edit until the deadline.

### Reviewer Reviews Proposal

1. Reviewer receives assignment.
2. Reviewer sees proposal details and review criteria.
3. Reviewer declares conflict or starts review.
4. Reviewer adds scores, recommendation, and notes.
5. Reviewer submits review.
6. Organizer sees review progress and aggregated signals.

### Program Lead Makes Decisions

1. Program lead filters proposals by track, score, topic, format, and review completeness.
2. Program lead shortlists candidates.
3. Program lead resolves conflicts, duplicates, and coverage gaps.
4. Program lead marks proposals as accepted, waitlisted, or rejected.
5. Program lead sends decision emails.
6. Accepted speakers confirm or decline.

### Accepted Talk Becomes Schedule Item

1. Confirmed proposal becomes a session.
2. Organizer assigns track, room, and time slot.
3. App checks for speaker conflicts.
4. Organizer exports or publishes the schedule.

## MVP Options

Given the accepted direction, MVP B is now the strongest base, extended with enough scheduling and communication to complete the conference lifecycle.

### MVP A - Organizer CFP Inbox

Focus:

- Event and CFP setup.
- Public submission form.
- Organizer proposal dashboard.
- Manual status changes.
- Decision email templates.

Best when:

- The first target is small meetups or internal events.
- Review workflow can stay informal.

### MVP B - Review-Centered CFP

Focus:

- Proposal intake.
- Reviewer assignment.
- Scoring criteria.
- Review progress dashboard.
- Shortlist and decision states.

Best when:

- The painful problem is committee review and decision making.
- Organizers already know how to collect submissions but struggle to review fairly.

### MVP C - Speaker Proposal Workspace

Focus:

- Speaker profiles.
- Proposal drafts.
- Proposal reuse.
- Submission tracking.
- Personal library of past proposals.

Best when:

- The app is meant for frequent speakers rather than event organizers.
- External submission integrations or exports will matter later.

## Refined MVP - Conference CFP Workflow

The first version should be organizer-first, but the speaker and reviewer experiences need to be polished enough that organizers trust the system with a real conference CFP.

### Included In The First Version

- Event and CFP setup.
- Required speaker accounts.
- Passwordless email login.
- Public CFP page.
- Speaker profile and proposal submission.
- Draft and edit-before-deadline support.
- Customizable proposal fields for conference-relevant metadata.
- Tracks, formats, levels, tags, and session duration.
- Reviewer invitation and assignment.
- Descriptive formal scoring rubric.
- Organizer-defined rubric levels.
- Blind review mode.
- Conflict-of-interest declaration.
- Review progress dashboard.
- Proposal comparison and shortlisting.
- Decision states: submitted, in review, shortlisted, accepted, waitlisted, rejected, withdrawn.
- Decision email templates.
- Direct email sending.
- Speaker confirmation after acceptance.
- Basic schedule builder for accepted talks.
- Speaker conflict detection across accepted sessions.
- CSV export for submissions, reviews, decisions, and schedule.

### Deferred From The First Version

- AI proposal writing.
- AI review summarization.
- File upload custom questions.
- Sponsor, ticketing, venue, hotel, or travel management.
- Complex attendee-facing conference website builder.
- Mobile apps.
- Multi-event organization analytics.
- Advanced schedule optimization.
- Advanced public page branding.
- Integrations with every external CFP platform.

### Scheduling Boundary

Scheduling should exist in the MVP, but stay narrow.

Include:

- Tracks.
- Rooms.
- Time slots.
- Session durations.
- Speaker conflict warnings.
- Schedule export.

Do not include yet:

- Attendee personalization.
- Session capacity planning.
- Room equipment inventory.
- Volunteer staffing.
- Complex constraint solving.

## Refined Role Flows

### Organizer Flow

1. Create conference and CFP.
2. Configure submission form, tracks, formats, levels, tags, and deadlines.
3. Publish CFP page.
4. Monitor submissions and incomplete drafts.
5. Invite reviewers and assign proposals.
6. Track review completion and scoring distribution.
7. Shortlist proposals.
8. Decide accepted, waitlisted, and rejected proposals.
9. Send decision emails.
10. Track speaker confirmations.
11. Build initial schedule from confirmed talks.
12. Export schedule and data.

### Speaker Flow

1. Open CFP page.
2. Create or access speaker profile.
3. Draft proposal.
4. Add co-speakers, format, level, track, and duration.
5. Submit proposal.
6. Edit before CFP deadline.
7. Receive decision.
8. Confirm, decline, or respond to organizer questions.

### Reviewer Flow

1. Accept reviewer invitation.
2. See assigned proposals.
3. Review anonymized proposal content.
4. Declare conflict of interest where needed.
5. Review proposals against rubric criteria.
6. Select described rubric levels for each criterion.
7. Add private notes and committee-visible comments.
8. Submit recommendation.
9. Revisit reviews if organizer requests recalibration.

### Blind Review Flow

1. Organizer enables blind review for the CFP.
2. Speaker identity fields are hidden from reviewers during review.
3. Reviewers see proposal content, format, level, track, tags, duration, and anonymized answers.
4. The app warns organizers when custom questions may reveal identity.
5. Reviewers can mark possible conflict if proposal content makes identity obvious.
6. Organizers can manage speaker identity and reviewer assignment outside the reviewer view.
7. Speaker identity is revealed when proposals move to shortlist.
8. Program leads use revealed identity for final program balance, speaker communication, and scheduling.

Blind review constraint:

> Blind review is a workflow promise, not a mathematical guarantee. The app should reduce identity leakage, warn about risky fields, and keep reviewer screens clean, but organizers remain responsible for process design.

### Rubric Review Flow

1. Organizer defines criteria, such as relevance, originality, clarity, audience fit, and practical value.
2. Each criterion has described levels instead of a bare number.
3. Organizer defines the level labels and descriptions for the CFP.
4. Reviewers choose one level per criterion.
5. The app can map levels to sortable values for aggregation, but the UI should emphasize descriptions.
6. Reviewers add a final recommendation: accept, lean accept, discuss, lean reject, or reject.
7. Program leads compare proposals by level distribution, recommendation, and comments.

Example rubric level shape:

| Level | Meaning |
| --- | --- |
| Strong | Clearly meets the criterion and stands out. |
| Good | Meets the criterion with minor uncertainty. |
| Mixed | Has promise but needs discussion. |
| Weak | Does not meet the criterion well enough. |

### Schedule Table Flow

1. Organizer creates conference days.
2. Organizer creates rooms and tracks.
3. Organizer creates time slots.
4. Accepted and confirmed proposals become schedulable sessions.
5. Organizer assigns each session to day, time slot, room, and track in a structured table.
6. The app detects conflicts before publishing or export.

Conflict detection should include:

- Same speaker in overlapping slots.
- Same room in overlapping slots.
- Session without confirmed speaker.
- Session duration longer than assigned slot.
- Duplicate placement of the same session.

### Speaker Account Flow

1. Speaker enters an email address to request a passwordless login link.
2. Speaker manages profile details separately from proposal content.
3. Speaker can submit multiple proposals for the same conference.
4. Speaker can edit proposals until the CFP deadline.
5. Speaker receives decision and confirmation tasks inside the account.
6. Speaker can confirm or decline accepted talks.

Passwordless login rule:

> Authentication should avoid passwords in v1. Email links are also useful for reviewer invitations, speaker decision links, and confirmation tasks.

### Proposal Form Flow

1. Organizer starts from fixed CFP fields.
2. Organizer adds custom questions for event-specific needs.
3. Each custom question uses one of the v1 supported types: short text, long text, single select, multi select, checkbox, or URL.
4. Each custom question has a visibility setting: reviewer-visible, organizer-only, or post-shortlist only.
5. The app warns when a reviewer-visible question may leak identity in blind review.
6. Speakers complete fixed fields and custom questions in one proposal editor.

Fixed proposal fields should include:

- Title.
- Abstract.
- Format.
- Track.
- Level.
- Duration.
- Tags.
- Audience.
- Key takeaways.
- Supporting links, with reviewer visibility controlled for blind review.
- Co-speakers.

### Email Flow

1. App uses a managed/default sender for v1.
2. App provides editable templates for submission confirmation, reviewer invitation, review reminder, acceptance, waitlist, rejection, and speaker confirmation.
3. Organizer previews recipient-specific variables before sending.
4. App sends emails directly.
5. App tracks sent, delivered if available, failed, and pending states.
6. Failed emails appear in an outbox that organizers can retry.

### Program Lead Flow

1. Review aggregate scores and comments.
2. Compare proposals within each track.
3. Balance program coverage by topic, level, format, and speaker mix.
4. Move proposals to shortlist.
5. Make final decisions.
6. Reveal speaker identity for final balancing if blind review was enabled.
7. Convert confirmed accepted proposals into sessions.
8. Place sessions into tracks, rooms, and time slots.
9. Resolve speaker conflicts.

## Product Shape

This should feel like an operational tool for conference committees:

- Dense, clear dashboards.
- Strong filtering and comparison.
- Explicit status transitions.
- Audit-friendly decision history.
- Low-friction public submission.
- Email communication tied to proposal state.

It should not feel like:

- A generic form builder.
- A marketing site builder.
- A speaker-only personal CRM.
- An AI-first review assistant.

## Resolved Product Decisions

- Primary user: both sides, organizer-first.
- Event type: conferences.
- Conference scope: one conference at a time.
- Authentication: passwordless email links.
- First prototype: submissions.
- Polish focus: public CFP and speaker flow.
- Review style: formal scoring.
- Scoring model: rubric levels with descriptions.
- Rubric configuration: organizer-defined levels.
- Review visibility: blind.
- Identity reveal: at shortlist.
- Speaker access: required accounts.
- Proposal form: fixed CFP fields plus custom questions.
- Custom question types: short text, long text, single select, multi select, checkbox, URL.
- Email mode: send directly from app.
- Email sender: managed/default sender.
- Email provider: Mailgun.
- Scheduling: structured table with conflict detection.
- Audit level: full audit trail from day one.
- Audit UI: capture data first, expose later.
- Branding: advanced branding later.
- Autosave: manual save is enough.
- Accepted stack: Rails monolith with SQLite, Hotwire, Tailwind CSS, Solid Queue, Action Mailer, custom passwordless auth, and separate audit SQLite database.
- Email delivery mode: simulated or real via environment switch.
- Real email provider: Mailgun.
- Speaker profile depth: conference basics only.
- Organizer setup pattern: checklist dashboard.
- Proposal editor layout: long form with section navigation.
- Co-speakers: include in Phase 1.
- Roles model: start with `user_roles` table.
- Staging target: VPS.
- VPS deployment: Kamal to any SSH-accessible VPS.
- Accepted database: SQLite.
- Audit database: separate SQLite database.
- Staging database: SQLite files on persistent VPS storage.
- Co-speaker email: email co-speakers too.
- Co-speaker template: separate co-speaker confirmation template.
- Role scope: conference-scoped roles.
- Audit snapshots: every update.
- Audit long text storage: truncate long text fields.
- Rails schema draft: accepted as the Phase 1 starting point.
- Supporting links: separate `proposal_links` table.
- Supporting links limit: maximum 5 links per proposal.
- Email body snapshots: store full rendered `email_deliveries.body_snapshot` from day one.
- Sessions: include database-backed sessions.
- Audit snapshot truncation limit: 4,000 characters per long text field.
- Speaker profile timing: draft immediately, require complete profile before final submission.
- Deployment operations details: deferred.
- App scaffolding timing: deferred.
- Future inquiries: include a free-text feedback field.
- AI scope: clean workflow app first.

## Remaining Product Decisions

1. Which deployment operations details should be selected later: VPS OS, backup mechanism, backup storage, staging monitoring, and production timing?
2. Should the next step be app scaffolding or more planning? Deferred.

## V1 Screen Map

### Public And Speaker Screens

- Public CFP page.
- Passwordless login request.
- Speaker dashboard.
- Speaker profile.
- Proposal editor.
- Proposal review and submit screen.
- Proposal status page.
- Acceptance confirmation page.

### Organizer Screens

- Conference setup.
- CFP settings.
- Form builder with fixed fields and custom questions.
- Rubric builder.
- Email template settings.
- Submission dashboard.
- Proposal detail.
- Reviewer management.
- Review assignment.
- Review progress dashboard.
- Shortlist and decision board.
- Email outbox and send history.
- Speaker confirmation tracker.
- Schedule table.
- Export center.

### Reviewer Screens

- Reviewer invitation and login.
- Review queue.
- Anonymized proposal detail.
- Rubric review form.
- Submitted review summary.

### Program Lead Screens

- Proposal comparison table.
- Shortlist view.
- Revealed speaker view after shortlist.
- Final decision workspace.
- Schedule conflict review.

## Suggested Build Phases

### Phase 1 - CFP Setup And Submissions

- Passwordless login.
- Public CFP page.
- Speaker profile.
- Fixed proposal fields.
- Custom questions.
- Draft and submit proposal.
- Organizer submission dashboard.
- Managed/default email sender.
- Full audit trail.

### Phase 2 - Review System

- Reviewer invitations.
- Blind review queue.
- Rubric builder.
- Rubric review form.
- Conflict-of-interest handling.
- Review progress dashboard.

### Phase 3 - Program Decisions And Email

- Proposal comparison.
- Shortlist flow with identity reveal.
- Accepted, waitlisted, rejected decisions.
- Email templates.
- Direct email sending and outbox.
- Speaker confirmation flow.

### Phase 4 - Schedule Table And Export

- Days, rooms, tracks, and time slots.
- Accepted session table.
- Conflict detection.
- Schedule export.
- Submission, review, and decision CSV exports.

## Phase 1 Prototype Spec - Submissions

Phase 1 should focus on the full speaker submission loop with just enough organizer setup to make the CFP configurable.

### Primary Goal

Prove this workflow:

> Speaker opens CFP -> signs in by email link -> completes profile -> drafts proposal -> answers custom questions -> reviews submission -> submits -> receives confirmation -> organizer sees the submission and audit trail.

### Prototype Screens

- Public CFP page.
- Passwordless email login request.
- Magic link landing/session creation.
- Speaker dashboard.
- Speaker profile.
- Proposal editor.
- Proposal preview.
- Submission confirmation.
- Organizer CFP setup.
- Organizer form/question setup.
- Organizer submissions table.
- Organizer proposal detail.
- Audit log.

### Public CFP Page Requirements

- Conference name, dates, location, and CFP deadline.
- Clear submission call to action.
- Tracks, formats, levels, duration options, and eligibility notes.
- Review process explanation, including blind review.
- Account requirement explained without friction-heavy language.
- Deadline and edit-before-deadline behavior.

### Speaker Submission Requirements

- Passwordless email login.
- Persistent speaker profile.
- One speaker can submit multiple proposals.
- Proposal drafts can be edited before the CFP closes.
- Manual save is enough for the first prototype.
- Required fields are clearly marked.
- Custom questions render according to configured type.
- URL fields validate URL shape.
- Single select and multi select use organizer-defined options.
- Checkbox questions support a clear true/false or acknowledgement use case.
- Speaker reviews the full proposal before final submission.
- Submission confirmation email is sent through the managed/default sender.

### Organizer Setup Requirements

- Configure conference basics.
- Configure CFP dates and timezone.
- Configure tracks, formats, levels, tags, and duration options.
- Configure custom questions using supported v1 question types.
- Mark custom questions as required or optional.
- Set custom question visibility for blind review.
- Publish or unpublish the CFP page.

### Audit Requirements

Full audit trail starts in Phase 1.

Audit data should be captured from day one, but a dedicated audit log UI can wait until after the first prototype. If audit evidence needs to be surfaced early, show a small event history on internal admin/debug views rather than adding a full product surface.

Capture:

- Login link requested.
- Login link sent.
- User session created.
- Speaker profile created or updated.
- Proposal draft created.
- Proposal draft updated.
- Proposal submitted.
- Submission confirmation email sent.
- Organizer changed CFP settings.
- Organizer changed form questions.
- Organizer viewed or changed proposal status.

Each audit event should include:

- Actor.
- Action.
- Target object.
- Timestamp.
- Relevant before/after metadata where useful.
- Request or session identifier when available.

### Phase 1 Non-Goals

- Reviewer assignment.
- Rubric review.
- Shortlisting.
- Acceptance or rejection decisions.
- Schedule table.
- File uploads.
- Custom sending domains.
- AI assistance.

### Phase 1 Success Criteria

- A speaker can complete and submit a proposal without organizer help.
- The public CFP and speaker flow feel ready for a real conference audience.
- Organizer can configure the CFP enough to collect meaningful submissions.
- Confirmation emails are sent by the app.
- Every important user and organizer action is auditable.
- Submitted proposal data is structured enough for the later blind review phase.

## Phase 1 Wireframe Notes

See [wireframe-notes.md](wireframe-notes.md) for screen-by-screen notes covering:

- Public CFP page.
- Passwordless login.
- Speaker dashboard and profile.
- Proposal editor, preview, and confirmation.
- Organizer setup.
- Form/question builder.
- Submission dashboard and proposal detail.

## Initial Data Model And Deployment Plan

See [data-model.md](data-model.md) for the initial Rails/SQLite model, including:

- Conferences and CFP settings.
- Speaker profiles.
- Proposals.
- Custom questions and answers.
- Passwordless login tokens.
- Email deliveries.
- Separate audit SQLite database.
- Later review, decision, and scheduling tables.

See [audit-database.md](audit-database.md) for the separate audit database page, including:

- Audit database path.
- AuditRecord connection model.
- Audit events table.
- Snapshot and redaction rules.
- Backup expectations.

See [deployment-plan.md](deployment-plan.md) for deployment planning, including:

- Local, staging, and production environments.
- Web and worker process split.
- Environment variables.
- VPS/Kamal staging recommendation.
- Render and Fly.io as alternate options.

## User Stories And Acceptance Criteria

See [user-stories.md](user-stories.md) for the Phase 1 stories covering:

- Public CFP discovery.
- Passwordless login.
- Speaker profile.
- Proposal drafts and submission.
- Co-speakers.
- Organizer setup.
- Custom questions.
- Mailgun-backed email delivery.
- Audit events.
- Role-based access.

## Phase 1 Implementation Plan

See [implementation-plan.md](implementation-plan.md) for the implementation sequence covering:

- Rails foundation.
- Migrations and models.
- Passwordless auth and conference-scoped roles.
- Organizer setup.
- Public CFP and speaker flow.
- Proposal editor and co-speakers.
- Mailgun email delivery.
- Audit snapshots.
- Organizer submissions.
- VPS staging.

## Rails Migrations And Schema Draft

See [schema-draft.md](schema-draft.md) for the proposed Rails/SQLite migration structure covering:

- Core conference and CFP tables.
- Conference-scoped roles.
- Passwordless login tokens.
- Speaker profiles, proposals, and co-speakers.
- Custom questions and answers.
- Mailgun-backed email deliveries.
- Audit events with truncated before/after snapshots.

## Current Recommendation

Start with a conference CFP workflow app for small to medium conferences with formal review committees.

The first useful product should make this loop work well:

> Open CFP -> collect proposals -> review fairly -> decide program -> notify speakers -> confirm speakers -> draft schedule.

Keep scheduling in the first version, but constrain it to accepted talks, rooms, tracks, time slots, speaker conflicts, and export. That gives organizers an end-to-end conference CFP workflow without pulling in the rest of conference operations.

Suggested MVP:

- Event and CFP setup.
- Public proposal submission page.
- Required speaker accounts and speaker profiles.
- Passwordless email links.
- Submissions-first prototype.
- Polished public CFP and speaker flow.
- Manual proposal saving.
- Organizer dashboard with proposal and review status.
- Reviewer assignment.
- Blind reviewer workspace.
- Descriptive formal scoring rubric.
- Organizer-defined rubric levels.
- Conflict-of-interest handling.
- Shortlist and decision workflow.
- Identity reveal at shortlist.
- Decision states.
- Decision email templates.
- Direct email sending and outbox.
- Managed/default sender for v1.
- Full audit trail.
- Audit captured before dedicated audit UI.
- Speaker confirmation workflow.
- Structured schedule table with conflict detection.
- CSV export.

## Step 12 Questions

Resolved:

- The revised SQLite schema draft is accepted as the starting point.
- Supporting links move to a separate `proposal_links` table.
- Each proposal can have at most 5 supporting links.
- Full rendered email body snapshots are stored from day one.
- Database-backed sessions are included.
- Separate co-speaker confirmation copy/template path is confirmed.
- Deployment operations decisions are deferred.
- App scaffolding timing is deferred.

Resolved:

- Audit snapshots truncate long text fields at 4,000 characters.
- Speakers can draft immediately, but final submission requires a complete speaker profile.

Free-text feedback is welcome. Push back on any product direction that feels wrong.

## Decision Log

- 2026-05-16: Started IDSW Talks app planning with feature candidates, core flows, MVP options, and first decision questions.
- 2026-05-16: User selected both-sided but organizer-first, conferences, full CFP lifecycle pain, formal scoring, and clean workflow app first.
- 2026-05-16: Refined scope toward a conference CFP workflow app with formal review, decision communication, speaker confirmation, and narrow scheduling.
- 2026-05-16: User selected one conference at a time, required speaker accounts, described rubric levels, blind review, and structured schedule table with conflict detection.
- 2026-05-16: Added concrete account, blind review, rubric, and scheduling flow constraints for v1.
- 2026-05-16: User selected passwordless email links, fixed CFP fields plus custom questions, organizer-defined rubric levels, direct app email sending, and identity reveal at shortlist.
- 2026-05-16: Added v1 screen map, build phases, proposal form behavior, email flow, and shortlist identity reveal behavior.
- 2026-05-16: User selected submissions as the first prototype, public CFP and speaker flow polish, custom question types excluding file upload, managed/default sender, and full audit trail from day one.
- 2026-05-16: Added Phase 1 submissions prototype spec with screens, requirements, audit events, non-goals, and success criteria.
- 2026-05-16: User selected wireframe notes, organizer setup screens included, audit captured first and exposed later, advanced branding later, and manual save instead of autosave.
- 2026-05-16: Added Phase 1 wireframe notes in `docs/initial-concept/wireframe-notes.md`.
- 2026-05-16: User selected technical stack recommendation, email delivery by environment switch, conference-basics speaker profiles, checklist organizer setup, and long proposal form with section navigation.
- 2026-05-16: Added technical stack recommendation in `docs/initial-concept/technical-stack.md`.
- 2026-05-16: User accepted Rails monolith, selected "Other" email provider, requested initial data model, requested deployment planning now, and requested detailed audit schema.
- 2026-05-16: Added initial data model in `docs/initial-concept/data-model.md` and deployment plan in `docs/initial-concept/deployment-plan.md`.
- 2026-05-16: User selected Mailgun, selected "Other" staging target, requested user stories and acceptance criteria, included co-speakers in Phase 1, and chose `user_roles`.
- 2026-05-16: Added Phase 1 user stories and acceptance criteria in `docs/initial-concept/user-stories.md`.
- 2026-05-16: User selected VPS staging, Phase 1 implementation plan, co-speaker emails, conference-scoped roles, and audit snapshots for every update.
- 2026-05-16: Added Phase 1 implementation plan in `docs/initial-concept/implementation-plan.md`.
- 2026-05-16: User selected Kamal to any SSH-accessible VPS, staging database on the VPS, Rails migrations/schema draft, separate co-speaker template, truncated long audit text, and free-text inquiry field going forward.
- 2026-05-16: Added Rails migrations/schema draft in `docs/initial-concept/schema-draft.md`.
- 2026-05-16: User reset the stack to SQLite instead of PostgreSQL and requested a separate audit database page.
- 2026-05-16: Updated technical stack, data model, schema draft, deployment plan, and implementation plan for SQLite; added `docs/initial-concept/audit-database.md`.
- 2026-05-31: User accepted the revised SQLite schema draft, selected a separate `proposal_links` table with a maximum of 5 links, accepted full email body snapshots, requested database-backed sessions, confirmed separate co-speaker confirmation copy, and deferred deployment and app scaffolding timing decisions.
- 2026-05-31: User selected 4,000 characters as the audit snapshot truncation limit and chose draft-immediately speaker flow with required profile completion before final submission.
