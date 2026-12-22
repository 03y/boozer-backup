# Boozer backup: manual setup

Work through these in order. Steps 1 to 3 collect the values you paste in at step 5.

## 1. Create the encryption key (on your own computer, not the server)

Install `age` (`brew install age` or `sudo apt install age`), then run:

```bash
age-keygen -o boozer-backup-key.txt
```

- Save the whole file in your password manager. **If you lose it, the backups can't be restored.**
- Copy the public key it prints (starts with `age1`). This is `AGE_RECIPIENT`.

## 2. Create the Telegram bot

1. In Telegram, message **@BotFather**, send `/newbot`, and follow the prompts. The token it gives you is `TELEGRAM_BOT_TOKEN`.
2. Open your new bot and send it any message. It can't message you until you do.
3. Get your chat ID:

   ```bash
   curl -s "https://api.telegram.org/botYOUR_TOKEN/getUpdates"
   ```

   The number after `"chat":{"id":` is `TELEGRAM_CHAT_ID`.

## 3. Set up OVH

In the OVHcloud control panel, open **Public Cloud**. Create a project if you don't have one, then go to **Storage > Object Storage**. Button names may differ slightly.

### Create two users

In the **Users** tab, create:

- `boozer-owner`, which will own the bucket. Its keys never go on the server.
- `boozer-backup`, which the server uses. Save its access key and secret key straight away, because the secret is shown only once. These are `S3_ACCESS_KEY` and `S3_SECRET_KEY`.

Two users are needed because OVH gives a bucket's owner full control whatever its policy says.

### Create the bucket

In the **Containers** tab, click **Create an object container**:

- **Type:** S3-compatible API
- **Name:** lowercase and unique, e.g. `boozer-backups-7f3k`. This is `S3_BUCKET`.
- **Deployment mode:** 3-AZ
- **Region:** Paris (`eu-west-par`), or Milan (`eu-south-mil`) if your server is in Paris. This is `S3_REGION`.
- **Versioning:** on
- **Object Lock:** on. It can't be added later.
- **User:** `boozer-owner`

### Lock new backups for 14 days

Open the bucket. In **Overview > Security**, click **Edit retention** next to Object Lock, then apply a default retention of **Governance**, **14 days**.

### Delete old backups

In the bucket's **Lifecycle** tab, create a rule for all objects:

- Expire current versions after **30 days**
- Expire noncurrent versions after **1 day**, keeping **0** newer versions

You need both settings. The first only hides old backups; the second deletes them.

### Limit the server's user

1. In `ovh-policy.json`, replace `YOUR_BUCKET` with your bucket name in both places.
2. In the **Users** tab, click `...` next to `boozer-backup`, choose **Import a policy**, and select the file.

This user can add and read backups but not delete them. Don't also add it to the bucket with a role.

## 4. Install the files on the server

Copy the archive over from your computer:

```bash
scp boozer-backup.tar.gz YOUR_SERVER:
```

Then on the server:

```bash
sudo apt update && sudo apt install -y age rclone curl
tar xzf boozer-backup.tar.gz && cd boozer-backup

sudo install -m 755 boozer-backup.sh boozer-backup-alert.sh /usr/local/bin/
sudo install -m 644 boozer-backup.service boozer-backup-alert.service boozer-backup.timer /etc/systemd/system/
sudo install -m 600 boozer-backup.env.example /etc/boozer-backup.env
sudo systemctl daemon-reload
```

## 5. Fill in the settings

```bash
sudo nano /etc/boozer-backup.env
```

Replace every `CHANGE_ME`. Check that `DB_NAME` matches the name shown by `sudo -u postgres psql -l`.

## 6. Test it

**Alert:** you should get a Telegram message.

```bash
sudo systemctl start boozer-backup-alert.service
```

**Backup:** the log should end with `Uploaded ...`, and the file should appear in the bucket.

```bash
sudo systemctl start boozer-backup.service
sudo journalctl -u boozer-backup -n 20
```

**Alert on failure:** set `DB_NAME=wrong` in the settings file, start the backup again, and check that you get a message. Then change it back.

## 7. Turn on the nightly run

```bash
sudo systemctl enable --now boozer-backup.timer
systemctl list-timers boozer-backup.timer
```

It runs at 03:15 server time. If the server is off then, it runs at the next boot.

## 8. Test a restore

Do this once now, then every few months.

1. Download the newest `.dump.age` file from the bucket in the OVH control panel.
2. On your own computer, decrypt it and copy it to the server:

   ```bash
   age -d -i boozer-backup-key.txt -o boozer.dump DOWNLOADED_FILE.dump.age
   scp boozer.dump YOUR_SERVER:
   ```

3. On the server, restore into a scratch database:

   ```bash
   sudo -u postgres createdb boozer_restore_test
   sudo cat boozer.dump | sudo -u postgres pg_restore --no-owner -d boozer_restore_test
   sudo -u postgres psql boozer_restore_test -c '\dt'
   ```

4. Clean up:

   ```bash
   sudo -u postgres dropdb boozer_restore_test
   rm boozer.dump
   ```

   Delete the decrypted copy on your computer too.

For a real restore onto a new server, create boozer's database user first. Then leave out `--no-owner` so it keeps ownership of its tables. The backup covers the database only, not Postgres users or their passwords.

## If the backup fails

```bash
sudo journalctl -u boozer-backup -n 50
```

- **`AccessDenied`:** check the bucket name in the policy, and that the policy is on `boozer-backup`.
- **`NoSuchBucket`:** check `S3_BUCKET` and `S3_REGION`.
- **`database ... does not exist`:** check `DB_NAME`.
