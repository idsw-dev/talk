# IDSW Talks Audit Database

Status: Draft with truncation limit selected
Last updated: 2026-05-31
Reference data model: [data-model.md](data-model.md)

## Purpose

Audit events use a separate SQLite database so append-only history does not compete with primary workflow tables.

Suggested path:

- `storage/production_audit.sqlite3`

Suggested migration path:

- `db/audit_migrate`

Suggested abstract model:

```ruby
class AuditRecord < ActiveRecord::Base
  self.abstract_class = true
  connects_to database: { writing: :audit }
end
```

## audit_events

Fields:

- `id`
- `actor_type`
- `actor_id`
- `action`
- `target_type`
- `target_id`
- `conference_id`
- `request_id`
- `session_id`
- `ip_address`
- `user_agent`
- `metadata_json`
- `before_snapshot_json`
- `after_snapshot_json`
- `snapshot_truncated`
- `created_at`

## Actions

Phase 1 audit actions:

- `login_link.requested`
- `login_link.sent`
- `login_link.consumed`
- `login_link.rejected`
- `session.created`
- `speaker_profile.created`
- `speaker_profile.updated`
- `proposal.created`
- `proposal.updated`
- `proposal.submitted`
- `proposal.withdrawn`
- `co_speaker.created`
- `co_speaker.updated`
- `co_speaker.deleted`
- `email_delivery.created`
- `email_delivery.sent`
- `email_delivery.failed`
- `cfp_settings.updated`
- `custom_question.created`
- `custom_question.updated`
- `custom_question.deleted`
- `cfp.published`
- `cfp.unpublished`

## Snapshot Rules

- Store before/after snapshots for every update.
- Truncate long text fields before storing snapshots.
- Redact raw login tokens.
- Redact API keys and secrets.
- Redact Mailgun API credentials.
- Do not store full request bodies.

Decision:

- Truncate long text fields at 4,000 characters.

Options:

- 1,000 characters per long text field: smallest audit footprint, but weak for reviewing proposal abstract changes.
- 4,000 characters per long text field: balanced default for abstracts and long answers while keeping snapshots bounded.
- 10,000 characters per long text field: preserves more proposal content but grows audit storage faster.

Selected default:

- 4,000 characters per long text field, with metadata showing original length and whether truncation occurred.

## Suggested Indexes

- `conference_id`
- `actor_type`, `actor_id`
- `target_type`, `target_id`
- `action`
- `created_at`
- `request_id`

## Backup Rule

The audit database must be backed up together with the primary database.

If using Litestream, replicate both:

- `storage/production.sqlite3`
- `storage/production_audit.sqlite3`

If using a backup script, use SQLite-safe backup commands, not plain file copy while the app is running.
