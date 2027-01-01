# IDSW Talks Technical Stack Recommendation

Status: Accepted - SQLite reset with database-backed sessions
Last updated: 2026-05-31
Reference plan: [plan.md](plan.md)
Reference wireframes: [wireframe-notes.md](wireframe-notes.md)

## Recommendation

Build Phase 1 as a Ruby on Rails monolith using SQLite:

- Rails 8+ full-stack app.
- SQLite for the primary app database.
- Separate SQLite database for audit events.
- Separate SQLite database for Solid Queue.
- Server-rendered HTML with Hotwire/Turbo and small Stimulus controllers.
- Tailwind CSS for styling.
- Action Mailer for app email.
- Mailgun for real transactional delivery.
- Environment-switched email mode: simulated locally, real in staging/production.
- Custom passwordless login.
- Database-backed sessions with signed session identifiers in browser cookies.
- Kamal deployment to any SSH-accessible VPS.
- Persistent storage volume for SQLite files.
- Litestream or SQLite Online Backup API based backup plan.

This resets the earlier PostgreSQL recommendation. PostgreSQL is no longer the target database for this app.

## Database Layout

Use multiple SQLite database files:

| Database | Purpose | Suggested path |
| --- | --- | --- |
| primary | App data: conferences, users, proposals, custom questions, email deliveries. | `storage/production.sqlite3` |
| audit | Append-only audit events and snapshots. | `storage/production_audit.sqlite3` |
| queue | Solid Queue job tables. | `storage/production_queue.sqlite3` |

The audit database is separated to keep high-volume, append-only operational history out of the primary workflow database.

## Why SQLite Fits

The app is currently:

- One conference at a time.
- Form-heavy.
- Workflow-heavy.
- Deployed to one VPS.
- Not realtime-heavy.
- Not multi-tenant at scale yet.

SQLite keeps the system simpler:

- No database server to run.
- Easier local/staging parity.
- Simple backup surface when database files are handled correctly.
- Strong fit for a single-node Rails app.

## Rails Multiple Database Plan

Use Rails multiple database support:

- Primary models inherit from `ApplicationRecord`.
- Audit models inherit from `AuditRecord`.
- Queue uses Solid Queue's database configuration.

Suggested abstract audit base:

```ruby
class AuditRecord < ActiveRecord::Base
  self.abstract_class = true
  connects_to database: { writing: :audit }
end
```

Audit writes should go through a small service object so controllers and models do not need to know about the audit database connection directly.

## Email Delivery

Use Mailgun through a provider adapter:

- `EMAIL_DELIVERY_MODE=simulate` for local/test.
- `EMAIL_DELIVERY_MODE=real` for staging/production.
- `EMAIL_PROVIDER=mailgun`.

In both modes, write `email_deliveries` in the primary database and audit events in the audit database.

## Deployment

Deploy with Kamal to any suitable SSH-accessible VPS.

SQLite files must live on persistent storage:

- App database.
- Audit database.
- Queue database.
- WAL and SHM files.

Do not treat SQLite files like disposable container filesystem data.

## Backups

SQLite backup planning matters because WAL mode produces additional files and simple file copy can be unsafe.

Recommended:

- Use Litestream for continuous replication of the database directory, or
- Use SQLite's Online Backup API / `.backup` based process for scheduled backups.

The backup plan must cover both primary and audit databases.

## Source Notes

- Rails multiple database guide covers setup and connection switching: https://guides.rubyonrails.org/active_record_multiple_databases.html
- Solid Queue documents SQLite queue database configuration for Rails apps: https://github.com/rails/solid_queue/
- Kamal installation docs cover SSH-based deployment, setup, and Rails secrets: https://kamal-deploy.org/docs/installation/
- SQLite WAL docs explain WAL mode and persistence: https://www.sqlite.org/wal.html
- SQLite Online Backup API documents safe backups of live databases: https://www.sqlite.org/backup.html
- Litestream documents streaming replication for SQLite: https://litestream.io/
- Mailgun Messages API docs: https://documentation.mailgun.com/docs/mailgun/api-reference/send/mailgun/messages

## Current Recommendation To Accept

Proceed with Rails + SQLite + separate audit SQLite database.

Next best step:

> Update the schema and implementation plan around primary SQLite plus audit SQLite, then scaffold the Rails app when the revised schema is accepted.
