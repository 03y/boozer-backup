#!/usr/bin/env bash
# Dumps the database, encrypts it with age, and uploads it to OVH Object Storage.
# Run by boozer-backup.service, which supplies the settings from /etc/boozer-backup.env.
set -euo pipefail
umask 077

for name in DB_NAME AGE_RECIPIENT S3_BUCKET S3_REGION S3_ACCESS_KEY S3_SECRET_KEY; do
  value="${!name:-}"
  if [[ -z "$value" || "$value" == *CHANGE_ME* ]]; then
    echo "$name is not set in /etc/boozer-backup.env" >&2
    exit 1
  fi
done

# Configure an rclone remote called "ovh" without a config file.
export RCLONE_CONFIG=/dev/null
export RCLONE_CONFIG_OVH_TYPE=s3
export RCLONE_CONFIG_OVH_PROVIDER=Other
export RCLONE_CONFIG_OVH_ENDPOINT="${S3_ENDPOINT:-https://s3.${S3_REGION}.io.cloud.ovh.net}"
export RCLONE_CONFIG_OVH_REGION="$S3_REGION"
export RCLONE_CONFIG_OVH_ACCESS_KEY_ID="$S3_ACCESS_KEY"
export RCLONE_CONFIG_OVH_SECRET_ACCESS_KEY="$S3_SECRET_KEY"
export RCLONE_CONFIG_OVH_NO_CHECK_BUCKET=true

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

dump="$workdir/db.dump"
file="${DB_NAME}-$(date -u +%Y%m%dT%H%M%SZ).dump.age"

pg_dump --format=custom --file="$dump" --dbname="$DB_NAME"

# Fail now, not on restore day, if the dump can't be read back.
pg_restore --list "$dump" > /dev/null

age --encrypt --recipient "$AGE_RECIPIENT" --output "$workdir/$file" "$dump"

# rclone checks the uploaded file against the local one before reporting success.
rclone copyto "$workdir/$file" "ovh:${S3_BUCKET}/${DB_NAME}/${file}"

echo "Uploaded ${DB_NAME}/${file} ($(stat -c %s "$workdir/$file") bytes)"
