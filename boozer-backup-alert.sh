#!/usr/bin/env bash
# Sends a Telegram message saying the backup failed.
# Run by boozer-backup-alert.service.
set -euo pipefail

: "${TELEGRAM_BOT_TOKEN:?is not set in /etc/boozer-backup.env}"
: "${TELEGRAM_CHAT_ID:?is not set in /etc/boozer-backup.env}"

text="Boozer backup FAILED on $(hostname) at $(date '+%Y-%m-%d %H:%M %Z').
Check: journalctl -u boozer-backup -n 50"

# The URL contains the token, so pass it on stdin to keep it out of the process list.
printf 'url = "%s/bot%s/sendMessage"\n' \
  "${TELEGRAM_API:-https://api.telegram.org}" "$TELEGRAM_BOT_TOKEN" |
  curl --config - --fail --silent --show-error \
    --max-time 20 --retry 5 --retry-connrefused --output /dev/null \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=${text}"
