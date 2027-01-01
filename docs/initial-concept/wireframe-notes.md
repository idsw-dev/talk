# IDSW Talks Phase 1 Wireframe Notes

Status: Draft with schema decisions applied
Last updated: 2026-05-31
Reference plan: [plan.md](plan.md)

## Scope

These notes cover the Phase 1 submissions prototype:

- Public CFP page.
- Passwordless login.
- Speaker profile and proposal submission.
- Organizer setup screens.
- Submission dashboard and proposal detail.

The prototype should include organizer setup screens, use manual save instead of autosave, defer advanced branding, and capture audit data without exposing a full audit log UI yet.

## Design Commitments

- Public CFP and speaker flow should feel polished enough for real conference speakers.
- Organizer setup should be practical and clear, but less polished than the speaker-facing flow in Phase 1.
- The public CFP page uses a fixed clean theme with basic conference content. Advanced branding comes later.
- Speaker forms use explicit Save draft, Preview, and Submit actions.
- Every important action records audit data, but audit history does not need a dedicated product UI in the first prototype.
- The app should explain blind review in plain language without making the submission flow feel legalistic.

## Global Navigation

### Public

- CFP page.
- Sign in / submit proposal.

### Speaker

- Dashboard.
- Profile.
- Proposals.
- Sign out.

### Organizer

- Setup.
- Submissions.
- Email.
- Settings.

For Phase 1, organizer navigation can be simple. Review, decisions, and scheduling can appear disabled or absent until later phases.

## Screen Flow

1. Public CFP page.
2. Passwordless login request.
3. Check your email confirmation.
4. Magic link landing.
5. Speaker dashboard.
6. Speaker profile.
7. Proposal editor.
8. Proposal preview.
9. Submission confirmation.
10. Organizer submissions table.
11. Organizer proposal detail.

Organizer setup can be completed before the public page is opened:

1. Conference setup.
2. CFP settings.
3. Form/question setup.
4. Preview public CFP.
5. Publish CFP.

## Public CFP Page

Purpose:

- Let speakers understand the conference, submission expectations, deadline, and review process.
- Convert interested speakers into proposal submitters.

Layout:

- Header with conference name and primary action.
- Hero area with conference name, event dates, location or online status, and CFP deadline.
- Primary button: Submit proposal.
- Secondary action: Sign in.
- Section for tracks and formats.
- Section for speaker expectations and eligibility.
- Section explaining blind review and review timeline.
- Section for important dates.
- FAQ or notes area.
- Footer with organizer contact.

Primary states:

- CFP open.
- CFP not yet open.
- CFP closed.
- Speaker already signed in.

Notes:

- Keep the first viewport focused on conference identity, deadline, and submit action.
- Do not include advanced branding controls in Phase 1.
- The page should still look intentional with a fixed clean theme.

## Passwordless Login Request

Purpose:

- Let speakers access their account without passwords.

Layout:

- Email input.
- Continue button.
- Short note explaining that a login link will be sent.

States:

- Empty email.
- Invalid email.
- Link sent.
- Rate limited.
- Email delivery failure.

Audit events:

- Login link requested.
- Login link sent.

## Magic Link Landing

Purpose:

- Create a session and route the user to the right place.

Layout:

- Loading state while token is verified.
- Success state with redirect to speaker dashboard.
- Error state for expired, already used, or invalid link.

Routing:

- New speaker goes to profile setup.
- Returning speaker goes to dashboard.
- Speaker who started from Submit proposal returns to proposal flow.

Audit events:

- User session created.
- Login link consumed.
- Login link rejected.

## Speaker Dashboard

Purpose:

- Give speakers a simple home for profile status and proposals.

Layout:

- Profile completion summary.
- Proposal list.
- New proposal button.
- CFP deadline reminder.

Proposal card content:

- Proposal title.
- Draft or submitted status.
- Last saved timestamp.
- Edit or view action.

States:

- No proposals yet.
- Draft proposal exists.
- Submitted proposal exists.
- CFP closed.

## Speaker Profile

Purpose:

- Collect speaker identity and contact details outside proposal review content.

Fields:

- Name.
- Email.
- Bio.
- Job title or affiliation.
- Location or timezone.
- Website.
- Social links.
- Optional notes for organizers.

Blind review behavior:

- Profile content is hidden from reviewers until shortlist.
- Organizers can view profile details.

Actions:

- Save profile.
- Continue to proposal.

Audit events:

- Speaker profile created.
- Speaker profile updated.

## Proposal Editor

Purpose:

- Let speakers write and revise a proposal before submission.

Layout:

- Persistent header with draft status, last saved timestamp, and deadline.
- Main form area.
- Side summary or sticky footer with Save draft, Preview, and Submit availability.

Fixed fields:

- Title.
- Abstract.
- Format.
- Track.
- Level.
- Duration.
- Tags.
- Audience.
- Key takeaways.
- Supporting links.
- Co-speakers.

Custom question types:

- Short text.
- Long text.
- Single select.
- Multi select.
- Checkbox.
- URL.

Manual save behavior:

- Show unsaved changes state.
- Save draft button persists changes.
- Preview uses latest saved data or prompts to save first.
- Submit is blocked until required fields are saved and valid.

Validation:

- Required fields.
- URL format.
- Single select must choose one option.
- Multi select respects configured min/max only if configured.
- Co-speaker email format if co-speaker email is collected.

Audit events:

- Proposal draft created.
- Proposal draft updated.

## Proposal Preview

Purpose:

- Let speakers review the exact submission before committing.

Layout:

- Read-only proposal summary.
- Profile summary.
- Custom question answers.
- Blind review reminder.
- Back to edit button.
- Submit proposal button.

States:

- Ready to submit.
- Missing required data.
- CFP closed while editing.

Audit events:

- Proposal submitted.

## Submission Confirmation

Purpose:

- Confirm that the proposal was received and set expectations.

Layout:

- Success message.
- Proposal title and submitted timestamp.
- What happens next.
- Edit-before-deadline note.
- Return to dashboard button.

Email:

- Submission confirmation email is sent through the managed/default sender.

Audit events:

- Submission confirmation email sent.

## Organizer Setup

Purpose:

- Let organizers configure enough CFP structure to collect real submissions.

Recommended layout:

- Checklist-style setup page.
- Sections for conference basics, CFP settings, proposal fields, custom questions, and publish controls.

Checklist items:

- Conference basics complete.
- CFP dates set.
- Tracks and formats configured.
- Proposal questions configured.
- Public page previewed.
- CFP published.

Actions:

- Save settings.
- Preview public CFP.
- Publish CFP.
- Unpublish CFP.

Audit events:

- Organizer changed conference settings.
- Organizer changed CFP settings.
- Organizer published CFP.
- Organizer unpublished CFP.

## Form And Question Setup

Purpose:

- Configure fixed field options and custom questions.

Layout:

- Fixed CFP field settings.
- Custom question list.
- Add question button.
- Question editor panel.

Custom question editor:

- Label.
- Help text.
- Type.
- Required toggle.
- Options for select fields.
- Reviewer visibility: reviewer-visible, organizer-only, or post-shortlist only.

Blind review guardrail:

- Show warning when a reviewer-visible question asks for identity-revealing information.

Audit events:

- Organizer added custom question.
- Organizer updated custom question.
- Organizer reordered custom questions.
- Organizer removed custom question.

## Organizer Submissions Table

Purpose:

- Let organizers monitor incoming submissions during Phase 1.

Columns:

- Title.
- Speaker.
- Status.
- Track.
- Format.
- Submitted at.
- Last updated.

Filters:

- Status.
- Track.
- Format.

Actions:

- Open proposal detail.
- Export submissions later.

States:

- No submissions.
- Drafts only.
- Submitted proposals.
- CFP closed.

Audit behavior:

- Viewing does not need to be emphasized in UI, but access can still be captured if needed.

## Organizer Proposal Detail

Purpose:

- Let organizers inspect a submitted proposal and speaker profile.

Layout:

- Proposal content.
- Speaker profile.
- Custom question answers.
- Submission metadata.
- Internal status.

Actions:

- Update internal status if needed.
- Return to submissions table.

Phase 1 status options:

- Draft.
- Submitted.
- Withdrawn.

Audit events:

- Organizer viewed proposal.
- Organizer changed proposal status.

## Email States

Managed/default sender is used in v1.

Submission confirmation states:

- Pending.
- Sent.
- Failed.

Phase 1 does not need a full email outbox UI, but failed email state should be stored so an organizer-facing outbox can be added later.

## Audit Data

Capture audit events from Phase 1, but do not add a full audit log UI yet.

Minimum audit fields:

- Actor.
- Action.
- Target object.
- Timestamp.
- Metadata.
- Session or request identifier when available.

Optional early visibility:

- Internal-only debug view.
- Small event list on organizer proposal detail.

## Open Wireframe Questions

Resolved:

- Organizer setup uses a checklist dashboard.
- Proposal editor uses a long form with section navigation.
- Co-speakers are included in Phase 1.
- Public CFP preview is available before publishing.
- Speakers can draft immediately.
- Final proposal submission is blocked until required speaker profile fields are complete.

Meaning:

- New speakers can enter the proposal editor before finishing their profile.
- The preview/submit flow must clearly show any missing required profile fields and route speakers back to complete them before submission.
