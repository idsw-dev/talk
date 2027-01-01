# IDSW Talks Deployment Plan

Status: SQLite reset - Kamal VPS, operations deferred
Last updated: 2026-05-31
Reference stack: [technical-stack.md](technical-stack.md)

## Deployment Direction

Deploy with Kamal to any suitable SSH-accessible VPS.

The exact VPS provider is not important for the plan. The important requirements are:

- SSH access.
- Docker support.
- Persistent disk storage.
- Enough memory for Rails web and worker processes.
- Backup target for SQLite database files.

## Runtime Shape

The app should run as:

- Rails web container.
- Rails worker container for Solid Queue.
- Persistent storage volume mounted for SQLite files.
- Optional Litestream process or backup job.

SQLite files:

- `storage/production.sqlite3`
- `storage/production_audit.sqlite3`
- `storage/production_queue.sqlite3`

WAL/SHM files must live beside their database files and be included in operational planning.

## Environments

### Local

- SQLite databases in `storage/`.
- `EMAIL_DELIVERY_MODE=simulate`.
- No external Mailgun calls by default.
- Worker can run via `bin/jobs` or dev process manager.

### Staging

- VPS deployed by Kamal.
- SQLite primary database on the VPS.
- SQLite audit database on the VPS.
- SQLite queue database on the VPS.
- Persistent storage volume mounted into the Rails container.
- `EMAIL_DELIVERY_MODE=simulate` first, then `real` once Mailgun credentials are ready.

### Production

- Same topology as staging.
- Real Mailgun delivery.
- Backup/restore process proven before launch.

## Kamal Notes

Kamal setup should include:

- App server reachable over SSH.
- Docker installed by Kamal setup or preinstalled.
- Registry credentials.
- `RAILS_MASTER_KEY`.
- Persistent storage mount for `/rails/storage`.
- Web and worker roles.

## Required Environment Variables

- `RAILS_ENV`
- `RAILS_MASTER_KEY`
- `SECRET_KEY_BASE`
- `APP_HOST`
- `EMAIL_DELIVERY_MODE`
- `EMAIL_PROVIDER`
- `DEFAULT_FROM_EMAIL`
- `EMAIL_API_KEY`
- `MAILGUN_DOMAIN`
- `MAILGUN_REGION`
- `LOGIN_LINK_TTL_MINUTES`

Use `EMAIL_PROVIDER=mailgun` when real delivery is enabled.

## Database Configuration

Use Rails multiple databases:

- `primary`
- `audit`
- `queue`

Suggested production paths:

- Primary: `storage/production.sqlite3`
- Audit: `storage/production_audit.sqlite3`
- Queue: `storage/production_queue.sqlite3`

The audit database should have its own migration path:

- `db/audit_migrate`

Solid Queue uses its own queue migration path:

- `db/queue_migrate`

## Backup Plan

Do not rely on plain file copy while the app is running.

Recommended options:

- Litestream to replicate `storage/*.sqlite3` files to object storage or another backup location.
- SQLite Online Backup API / `.backup` command for scheduled backups.

Backup must include:

- Primary database.
- Audit database.
- Queue database if job continuity matters.

At minimum, primary and audit databases must be recoverable together.

## Deployment Checklist

### Before First Staging Deploy

- Rails app boots in production mode.
- `/up` health check responds.
- Kamal deploy config has persistent storage volume.
- SQLite database paths are inside the persistent volume.
- Primary migrations run.
- Audit migrations run.
- Queue migrations run.
- Web and worker roles run.
- Simulated email delivery creates `email_deliveries`.
- Audit events write to the audit database.

### Before Real Email

- Mailgun sender domain configured.
- Mailgun API key stored as secret.
- `EMAIL_DELIVERY_MODE=real` tested in staging.
- Bounce/failure behavior recorded in `email_deliveries`.

### Before Production

- Backup and restore tested.
- Secrets audited.
- Rate limiting added for login link requests.
- Error monitoring chosen or deferred explicitly.
- Disk space monitoring in place.

## Source Notes

- Kamal installation docs cover SSH-based setup and Rails secrets: https://kamal-deploy.org/docs/installation/
- Rails multiple database guide covers setup and migration paths: https://guides.rubyonrails.org/active_record_multiple_databases.html
- Solid Queue documents SQLite queue database configuration: https://github.com/rails/solid_queue/
- SQLite WAL docs explain WAL mode and related files: https://www.sqlite.org/wal.html
- SQLite Online Backup API documents safe backup of live databases: https://www.sqlite.org/backup.html
- Litestream documents streaming SQLite replication: https://litestream.io/

## Open Deployment Questions

Deferred until later:

1. Which OS image should the VPS use?
2. Should backup use Litestream or scheduled SQLite `.backup`?
3. Where should backups be stored?
4. Should production deployment wait until Phase 1 submission flow is complete?
5. Should monitoring be installed on the VPS during staging or deferred?
