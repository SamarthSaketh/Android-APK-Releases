# The shared release pipeline

Every app releases through one workflow that lives here, instead of a copy in each
repository. An app repository holds only a caller workflow of about fifteen lines.

## How a release happens

1. Set `version` in the app's `app.json` and write `release-notes.txt` next to it.
2. Push a version tag, for example `v1.1.0`. The tag must match `version`, or the run stops.
3. The shared workflow runs the app's checks, resolves the native fingerprint, and then
   either publishes an over-the-air update (when only JavaScript changed) or builds a new
   APK on EAS, uploads it to the app's folder in the R2 bucket, and refreshes `latest.json`.
4. The APK is mirrored into a GitHub release here, as the archive.
5. A mail goes out with the app's icon, the version, build number, download size,
   release notes and a download button — on a failed run too, naming the step that
   stopped it. The icon is scaled to 144px and kept at `<app>/icon.png` in the bucket,
   refreshed on every run, so the mail loads it from R2 rather than carrying it.

## The caller workflow

```yaml
name: release

on:
  pull_request:
  push:
    tags: ["v*"]
  workflow_dispatch:
    inputs:
      force_build:
        description: Build a new APK even if the native code is unchanged
        type: boolean
        default: false

jobs:
  release:
    uses: SamarthSaketh/Android-APK-Releases/.github/workflows/release-android.yml@main
    with:
      app_slug: cloudsentinel
      app_name: CloudSentinel
      workspace: apps/mobile
      force_build: ${{ inputs.force_build || false }}
    secrets: inherit
```

`workspace` is the folder holding `app.json`. Add `install_dir` when the lockfile sits
at the repository root instead, and `native_workflow: generic` when `android/` is committed.

## Secrets, per app repository

`secrets: inherit` passes the calling repository's own secrets through, so each app keeps
its own and nothing is shared here.

| Secret | What it is for |
| --- | --- |
| `EXPO_TOKEN` | EAS builds and updates |
| `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | uploading to the R2 bucket |
| `APK_RELEASES_TOKEN` | mirroring the APK into a release here |
| `RELEASE_EMAIL_TO` | you: every run, success and failure |
| `RELEASE_EMAIL_TO_ON_SUCCESS` | the app's users: successful releases only, comma separated |
| `SMTP_HOST`, `SMTP_USER`, `SMTP_PASSWORD` | how it is sent; `SMTP_PORT` defaults to 587 |
| `RESEND_API_KEY` | an alternative to the SMTP three |
| `RELEASE_EMAIL_FROM` | optional; defaults to `<app> Builds <SMTP_USER>` |

Without a way to send, or with no recipient, the mail is skipped and the run still passes.

### Who gets what

A failed run is mailed to `RELEASE_EMAIL_TO` alone. A successful one goes out twice: the
same mail to you, and a second one to `RELEASE_EMAIL_TO_ON_SUCCESS` with the tag, the
commit and the workflow link taken out, since those mean nothing to a user.

### Choosing how to send

Gmail with an app password (Google Account → Security → 2-Step Verification → App
passwords) reaches anybody and costs nothing: `SMTP_HOST smtp.gmail.com`,
`SMTP_USER` your address, `SMTP_PASSWORD` the sixteen-character app password.
Resend is the alternative, but on its free tier without a verified domain it will only
deliver to the address that owns the Resend account — so it cannot reach the users.

## Files here

- `release-android.sh` — decides between an update and a build, then publishes.
- `prune-r2-apks.sh` — keeps an app's folder in the bucket under its size cap.
- `publish-icon.sh` — scales the launcher icon from `app.json` and uploads it.
- `notify-build.py` — composes and sends the mail.

## Trying the mail without sending one

`MAIL_PREVIEW_PATH=/tmp/mail.html ./pipeline/notify-build.py` writes the mail to that
path instead of sending it, with whatever values are in the environment. Useful for
changing the wording or the layout.
