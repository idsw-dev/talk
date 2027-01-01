# IDSW Talks Initial Data Model

Status: SQLite schema accepted with proposal links and sessions
Last updated: 2026-05-31
Reference plan: [plan.md](plan.md)
Reference stack: [technical-stack.md](technical-stack.md)
Reference audit database: [audit-database.md](audit-database.md)

## Scope

This model covers Phase 1 using SQLite.

Phase 1 includes:

- One conference at a time.
- Primary SQLite database for app workflow data.
- Separate SQLite database for audit events.
- Separate SQLite database for Solid Queue.
- Passwordless email login.
- Database-backed sessions.
- Conference-scoped `user_roles`.
- Conference basics and CFP settings.
- Speaker profiles with conference basics only.
- Proposals.
- Proposal links, limited to 5 per proposal.
- Co-speakers.
- Fixed proposal fields.
- Custom questions and answers.
- Mailgun email delivery with simulated or real delivery mode.

## Database Files

| Database | Purpose | Suggested path |
| --- | --- | --- |
| primary | App workflow data. | `storage/production.sqlite3` |
| audit | Append-only audit events. | `storage/production_audit.sqlite3` |
| queue | Solid Queue jobs. | `storage/production_queue.sqlite3` |

Audit schema details live in [audit-database.md](audit-database.md).

## Modeling Principles

- Keep app workflow data in the primary database.
- Keep audit events in the audit database.
- Keep custom question definitions structured.
- Store flexible values as JSON-compatible text/JSON columns instead of PostgreSQL-specific JSONB.
- Separate speaker identity from proposal content to support blind review later.
- Keep email provider-specific data out of domain tables.
- Keep the schema friendly to Rails migrations and SQLite storage.

## Primary Database Tables

### conferences

Stores the single conference being configured.

Fields:

- `id`
- `name`
- `slug`
- `description`
- `starts_on`
- `ends_on`
- `location_name`
- `timezone`
- `contact_email`
- `status`
- `created_at`
- `updated_at`

### cfp_settings

Stores CFP-specific configuration.

Fields:

- `id`
- `conference_id`
- `opens_at`
- `closes_at`
- `edit_deadline_at`
- `public_title`
- `public_intro`
- `eligibility_notes`
- `review_process_notes`
- `blind_review_enabled`
- `published_at`
- `created_at`
- `updated_at`

### tracks

Fields:

- `id`
- `conference_id`
- `name`
- `description`
- `position`
- `active`
- `created_at`
- `updated_at`

### session_formats

Fields:

- `id`
- `conference_id`
- `name`
- `description`
- `default_duration_minutes`
- `position`
- `active`
- `created_at`
- `updated_at`

### audience_levels

Fields:

- `id`
- `conference_id`
- `name`
- `description`
- `position`
- `active`
- `created_at`
- `updated_at`

### proposal_tags

Fields:

- `id`
- `conference_id`
- `name`
- `position`
- `active`
- `created_at`
- `updated_at`

### users

Fields:

- `id`
- `email`
- `last_login_at`
- `created_at`
- `updated_at`

### user_roles

Conference-scoped roles.

Fields:

- `id`
- `user_id`
- `conference_id`
- `role`
- `created_at`
- `updated_at`

Role values:

- `speaker`
- `organizer`
- `reviewer`
- `program_lead`

### login_tokens

Passwordless login tokens.

Fields:

- `id`
- `user_id`
- `email`
- `token_digest`
- `purpose`
- `expires_at`
- `used_at`
- `requested_ip`
- `requested_user_agent`
- `created_at`
- `updated_at`

Rules:

- Store digest only.
- Never store raw tokens in audit data.
- Tokens are single-use and expire.

### sessions

Database-backed signed session records.

Fields:

- `id`
- `user_id`
- `session_id`
- `data`
- `expires_at`
- `last_seen_at`
- `ip_address`
- `user_agent`
- `revoked_at`
- `created_at`
- `updated_at`

Rules:

- Browser cookies should contain only a signed session identifier.
- Server-side session data lives in the primary database.
- Sessions can be expired or revoked without changing login token history.

### speaker_profiles

Conference-basics speaker identity.

Fields:

- `id`
- `user_id`
- `name`
- `bio`
- `job_title`
- `affiliation`
- `location`
- `timezone`
- `website_url`
- `social_url`
- `organizer_notes`
- `created_at`
- `updated_at`

### proposals

Fields:

- `id`
- `conference_id`
- `speaker_profile_id`
- `title`
- `abstract`
- `session_format_id`
- `track_id`
- `audience_level_id`
- `duration_minutes`
- `audience`
- `key_takeaways`
- `status`
- `submitted_at`
- `withdrawn_at`
- `last_saved_at`
- `created_at`
- `updated_at`

Phase 1 status values:

- `draft`
- `submitted`
- `withdrawn`

### proposal_links

Supporting links attached to a proposal.

Fields:

- `id`
- `proposal_id`
- `url`
- `label`
- `position`
- `created_at`
- `updated_at`

Rules:

- A proposal can have at most 5 supporting links.
- URL format must be validated.
- Link order is controlled by `position`.

### proposal_taggings

Fields:

- `id`
- `proposal_id`
- `proposal_tag_id`
- `created_at`

### co_speakers

Included in Phase 1.

Fields:

- `id`
- `proposal_id`
- `name`
- `email`
- `bio`
- `affiliation`
- `position`
- `confirmation_email_sent_at`
- `created_at`
- `updated_at`

Rules:

- Co-speaker identity is hidden from reviewers before shortlist.
- Co-speakers receive their own confirmation email.

### custom_questions

Fields:

- `id`
- `conference_id`
- `label`
- `help_text`
- `question_type`
- `required`
- `visibility`
- `position`
- `active`
- `settings_json`
- `created_at`
- `updated_at`

Question types:

- `short_text`
- `long_text`
- `single_select`
- `multi_select`
- `checkbox`
- `url`

Visibility values:

- `reviewer_visible`
- `organizer_only`
- `post_shortlist_only`

### custom_question_options

Fields:

- `id`
- `custom_question_id`
- `label`
- `value`
- `position`
- `active`
- `created_at`
- `updated_at`

### proposal_answers

Fields:

- `id`
- `proposal_id`
- `custom_question_id`
- `answer_text`
- `answer_json`
- `created_at`
- `updated_at`

Storage rules:

- Short text, long text, URL, and checkbox can use `answer_text`.
- Multi select can use `answer_json`.
- Single select can use `answer_text` or `answer_json`, but the implementation should choose one convention.

### email_templates

Fields:

- `id`
- `conference_id`
- `template_key`
- `subject`
- `body`
- `active`
- `created_at`
- `updated_at`

Phase 1 template keys:

- `login_link`
- `submission_confirmation`
- `co_speaker_submission_confirmation`

### email_deliveries

Fields:

- `id`
- `conference_id`
- `template_key`
- `recipient_email`
- `subject`
- `body_snapshot`
- `delivery_mode`
- `provider`
- `provider_message_id`
- `status`
- `error_message`
- `metadata_json`
- `deliverable_type`
- `deliverable_id`
- `sent_at`
- `failed_at`
- `created_at`
- `updated_at`

Delivery modes:

- `simulate`
- `real`

Provider:

- `mailgun`

Rules:

- Store the full rendered email body in `body_snapshot` from day one.
- Email body snapshots make later delivery diagnosis and audit review possible even if templates change.

## Later Phase Tables

Later phases can add:

- `reviewer_assignments`
- `rubrics`
- `rubric_criteria`
- `rubric_levels`
- `reviews`
- `review_scores`
- `decisions`
- `schedule_slots`

## Open Data Model Questions

None for Phase 1 schema.

Selected decisions:

- Long text audit snapshots truncate at 4,000 characters.
- Speakers can draft immediately, but final submission requires a complete speaker profile.
