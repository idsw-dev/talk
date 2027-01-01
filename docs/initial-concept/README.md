# IDSW Talks Initial Concept

These documents describe the initial plan for IDSW Talk. See the [local guide](../local-operator-guide.md) for the current setup.

## Product Direction

IDSW Talks starts as an organizer-first conference CFP workflow app. The first useful product should support the full proposal intake loop while keeping later review, decision, and scheduling work visible in the plan.

The core product loop is:

> Open CFP -> collect proposals -> review fairly -> decide program -> notify speakers -> confirm speakers -> draft schedule.

## Phase 1 Focus

Phase 1 is submissions-first:

- Organizer configures one conference and CFP.
- Public CFP page explains deadline, tracks, formats, eligibility, and blind review.
- Speakers sign in with passwordless email links.
- Speakers complete a basic profile.
- Speakers create, manually save, preview, and submit proposals.
- Proposals can include up to 5 supporting links stored as `proposal_links`.
- Co-speakers can be added and notified.
- Organizer can monitor submitted proposals.
- Mailgun-backed email delivery is available behind an environment switch.
- Important actions are captured in a separate audit SQLite database.

## Copied Planning Set

- [Product flows](../phase-flows.md)
- [Phase 1 hardening inventory](../phase-one-hardening.md)
- [Local operator guide](../local-operator-guide.md)
- [Project plan](plan.md)
- [Wireframe notes](wireframe-notes.md)
- [Technical stack](technical-stack.md)
- [Initial data model](data-model.md)
- [Audit database](audit-database.md)
- [Deployment plan](deployment-plan.md)
- [User stories](user-stories.md)
- [Implementation plan](implementation-plan.md)
- [Rails schema draft](schema-draft.md)

## Current Baseline

The accepted baseline is Rails 8+, SQLite, Hotwire/Turbo, Stimulus, Tailwind CSS, Solid Queue, Action Mailer, Mailgun, custom passwordless authentication, database-backed sessions, Kamal deployment to a VPS, and separate SQLite files for primary app data, audit events, and queue jobs.
