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
| `RELEASE_EMAIL_TO` | who the build mail goes to, comma separated |
| `RESEND_API_KEY` | sending it |
| `RELEASE_EMAIL_FROM` | optional; defaults to `<app> Builds <onboarding@resend.dev>` |

Without `RESEND_API_KEY` or `RELEASE_EMAIL_TO` the mail is skipped and the run still passes.

## Files here

- `release-android.sh` — decides between an update and a build, then publishes.
- `prune-r2-apks.sh` — keeps an app's folder in the bucket under its size cap.
- `publish-icon.sh` — scales the launcher icon from `app.json` and uploads it.
- `notify-build.py` — composes and sends the mail.

## Trying the mail without sending one

`MAIL_PREVIEW_PATH=/tmp/mail.html ./pipeline/notify-build.py` writes the mail to that
path instead of sending it, with whatever values are in the environment. Useful for
changing the wording or the layout.
