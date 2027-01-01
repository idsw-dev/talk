# Phase 2 Review System

Status: implemented
Last updated: 2026-10-01

## Delivered flow

Organizers create versioned rubrics with ordered criteria, described score levels, and optional committee-visible comments. Activating a new version leaves existing assignments bound to their original rubric.

Reviewer administration is conference-scoped. Adding or removing a reviewer requires a fresh passkey verification bound to the exact action and target. Adding a reviewer queues a passwordless invitation to the shared review pool. Every reviewer can review every submitted proposal, and passkey-verified organizers can use the same reviewer perspective and submit reviews. Review-pool assignments are provisioned when a role, rubric, or submitted proposal changes; queue and API GET requests never create them. Organizers monitor review states in one aggregate row per proposal, filter by track, reviewer, status, recommendation, score level, reviewer completion, and minimum average score, and inspect recommendation, score-level, reviewer-completion, conflict, and disagreement signals.

Reviewers remain magic-link-only. Their queue shows only assigned proposal content. Review pages exclude speaker profiles, co-speakers, organizer-only answers, and post-shortlist-only answers. Reviewer-visible free text carries an identity-leak warning. Reviewers may save drafts, declare a conflict, or submit one described level per active criterion plus a recommendation, private notes, and optional committee comments. A reviewer reopens a submitted review before changing it. A passkey-elevated organizer can change only that organizer's own submitted rating in place. The rating keeps its ID and submitted state, and the audit log records the complete before and after values. Private rating values in this audit record are visible only to the rating author.

Program leads require a passkey-elevated session. The comparison view shows criterion-level rubric distributions, recommendation counts, committee comments, and track coverage but never private reviewer notes. Shortlisting requires a fresh assertion bound to `shortlist:<proposal_id>`. Identity reveal is allowed only after shortlist and requires a separate assertion bound to `identity_reveal:<proposal_id>`.

## Data model

- `rubrics`, `rubric_criteria`, `rubric_levels`
- `reviewer_assignments`
- `reviews`, `review_scores`
- proposal `review_state`, `shortlisted_at`, and `identity_revealed_at`

Assignments are created automatically from the shared pool and enforce a single reviewer–proposal pair, an eligible reviewer or organizer role in the same conference, and a rubric and proposal from that conference. Conflicted assignments remain visible in the pool. Submitted assignments cannot be removed.

## Audit coverage

Audit events record rubric versions, reviewer-role grants and removals, invitation queueing, assignment creation and removal, reviewer views, conflicts, draft saves, submissions, submitted-organizer rating edits, shortlist changes, and identity reveal. A submitted-organizer rating edit does not complete unless its full audit record is durable. The rating author can read the private before and after values; other organizers see only that the edit happened. Existing audit redaction excludes token, challenge, and credential material.

## Verification

The review-specific model and integration suite covers conference invariants, complete rubric submission, reviewer reopen rules, organizer in-place edits, complete audit records, sensitive audit visibility, conflict handling, blind-field exclusions, invitation and step-up behavior, progress visibility, committee/private comment separation, shortlist gating, and identity reveal. Run the complete project checks with:

```sh
mise exec -- bin/ci
```

Hardware-backed passkey interaction still needs a manual browser check in the deployment origin because WebAuthn credentials bind to that origin.
