# Boozer backup

Nightly encrypted backups of a boozer PostgreSQL database to OVHcloud Object Storage, with a Telegram message if one fails.

This is an unofficial community setup.

## How it works

Every night at 03:15 server time, a systemd timer starts a script that:

1. Dumps the database with `pg_dump` and checks that the dump can be read.
2. Encrypts it with [`age`](https://github.com/FiloSottile/age). The server only has the public key, so it can't decrypt its own backups.
3. Uploads it to an S3-compatible bucket with `rclone`.

If any step fails, systemd starts a second service that sends you a Telegram message.

With the recommended bucket settings, each backup can't be deleted for 14 days and is removed after about 30. The server's own credentials can add and read backups, but not delete them.

## Requirements

- Ubuntu with systemd. Tested on Ubuntu 24.04; other Debian-based systems should work.
- PostgreSQL installed on the host, with the usual `postgres` system user. **Postgres in Docker isn't supported without changes.**
- `age`, `rclone` and `curl`
- An OVHcloud account with a Public Cloud project
- A Telegram account

## Setup

Follow [MANUAL_INSTRUCTIONS.md](MANUAL_INSTRUCTIONS.md). It covers the encryption key, Telegram bot, OVH bucket, installation, testing and restoring.

If you cloned this repository onto your server, skip the `scp` and `tar` commands in step 4 and run the rest from the cloned folder.

Three things to know before you start:

- **Keep the private key safe.** Store it in a password manager, not on the server. If you lose it, your backups can't be restored.
- **Turn on Object Lock when you create the bucket.** It can't be added later.
- **Test a restore.** A successful upload doesn't prove that you can get your data back.

## Settings

Settings live in `/etc/boozer-backup.env`, which should be owned by root with mode 600. Start from [`boozer-backup.env.example`](boozer-backup.env.example).

| Setting | What it is |
| --- | --- |
| `DB_NAME` | Database name, as shown by `sudo -u postgres psql -l` |
| `AGE_RECIPIENT` | Your `age` public key, starting with `age1` |
| `S3_BUCKET` | Bucket name only, not a URL |
| `S3_REGION` | Region code in lowercase, e.g. `eu-west-par` |
| `S3_ACCESS_KEY`, `S3_SECRET_KEY` | Keys for the limited backup user, not the bucket owner |
| `TELEGRAM_BOT_TOKEN` | Token from @BotFather |
| `TELEGRAM_CHAT_ID` | Your chat ID with the bot |
| `S3_ENDPOINT` | Optional. Overrides the OVH address, for other S3-compatible providers (untested) |

To change the time, run `sudo systemctl edit --full boozer-backup.timer` and edit `OnCalendar`.

## Useful commands

```bash
# Run a backup now
sudo systemctl start boozer-backup.service

# See what happened
sudo journalctl -u boozer-backup -n 50

# See when the next one runs
systemctl list-timers boozer-backup.timer

# Send a test alert
sudo systemctl start boozer-backup-alert.service
```

## Troubleshooting

**The test alert says the backup failed.** That's expected. The alert always uses the same wording, so receiving it means Telegram is working.

**`pq plugin: couldn't start plugin`.** Your key is post-quantum (it starts with `age1pq1`) and the server's `age` is older than 1.3.0. Either install a newer version from the [`age` releases page](https://github.com/FiloSottile/age/releases) into `/usr/local/bin`, or use a classic key. The computer you restore on needs 1.3.0 or later too.

**Telegram's `getUpdates` returns `"result":[]`.** Open your bot, send it a message, then run the command again.

**`AccessDenied`.** Check that `ovh-policy.json` has your bucket name in both places and was imported for the backup user.

## Limitations

- You're only alerted when a backup runs and fails. If the server is down or the timer is disabled, you won't hear anything. An external check such as [Healthchecks.io](https://healthchecks.io) can cover that.
- You can lose up to a day of data, because backups are nightly.
- Only the database is backed up, not Postgres users, their passwords or any other files.

## Files

| File | Purpose |
| --- | --- |
| `boozer-backup.sh` | Dumps, encrypts and uploads the database |
| `boozer-backup.service` | Runs the backup |
| `boozer-backup.timer` | Starts it every night |
| `boozer-backup-alert.sh` | Sends the Telegram message |
| `boozer-backup-alert.service` | Runs the alert when a backup fails |
| `boozer-backup.env.example` | Settings template |
| `ovh-policy.json` | Limits what the server's OVH user can do |

## Security

Never commit your real `.env` file, your `age` private key, or any database dumps.
