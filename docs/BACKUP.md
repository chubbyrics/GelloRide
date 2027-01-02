# Weekly database backup

## Set up (once)
GitHub repo > Settings > Secrets and variables > Actions > New repository secret.

1. `BACKUP_DB_URL`: Supabase > Connect > **Session pooler** connection string, with the database password filled in.
2. `BACKUP_PASSPHRASE`: a long password (20+ characters). Keep your own copy. Without it the backups cannot be opened.

Then Actions > Weekly database backup > Run workflow, to check it works.

## Keep
- Backups are kept 90 days. Download one now and then to your own drive.
- Also keep `DATA_KEY` (or `JWT_SECRET` if `DATA_KEY` is not set). Photos in a backup cannot be opened without it.

## Open a backup
    gpg -o backup.dump -d gelloride-YYYY-MM-DD.dump.gpg
    pg_restore --no-owner --no-privileges -d "<connection string of an EMPTY database>" backup.dump

GitHub may pause schedules in a public repo after 60 days with no commits. Check the Actions tab now and then.
