#!/usr/bin/env bash
# Publishes the tagged commit of one Expo app: an over-the-air update when the native
# layer is unchanged, otherwise a new APK uploaded to the shared R2 bucket.
#
# Shared by every app. Everything app-specific arrives as an environment variable,
# so this file is never copied into an app repository.
#
#   APP_DIR          folder holding app.json, relative to the repository root (default .)
#   APP_SLUG         prefix in the R2 bucket and in APK file names, e.g. cloudsentinel
#   NATIVE_WORKFLOW  managed (no committed android/) or generic (android/ is committed)
#   R2_BUCKET        shared bucket name
#   R2_ENDPOINT      S3 endpoint of the R2 account
#   PREFIX_SIZE_LIMIT  bytes this app may hold in the bucket
#   FORCE_BUILD      true to build an APK even when only JavaScript changed
#   EAS_CLI_VERSION  pinned eas-cli version
set -euo pipefail

: "${EXPO_TOKEN:?Add the EXPO_TOKEN repository secret}"
: "${R2_ACCESS_KEY_ID:?Add the R2_ACCESS_KEY_ID repository secret}"
: "${R2_SECRET_ACCESS_KEY:?Add the R2_SECRET_ACCESS_KEY repository secret}"
: "${GITHUB_SHA:?}"
: "${GITHUB_REF_NAME:?Run this from a version tag, for example v1.0.0}"
: "${APP_SLUG:?}"

pipeline_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(pwd)"
cd "${APP_DIR:-.}"

for name in EXPO_PUBLIC_UPDATE_MANIFEST_URL ${REQUIRED_ENV:-}; do
  grep -Eq "^$name=.+" .env.production || { echo "Set $name in ${APP_DIR:-.}/.env.production" >&2; exit 1; }
done
jq -e '.expo.extra.eas.projectId and .expo.updates.url' app.json > /dev/null \
  || { echo "app.json is not linked to an Expo project yet: run eas init and eas update:configure" >&2; exit 1; }

# The tag names the version, so a release can never publish a number other than the one it is tagged with.
tagged="${GITHUB_REF_NAME#v}"
tagged="${tagged#"$APP_SLUG"-v}"
version="$(jq -er '.expo.version' app.json)"
[[ "$tagged" == "$version" ]] \
  || { echo "Tag $GITHUB_REF_NAME does not match version $version in app.json" >&2; exit 1; }

# With android/ committed the APK takes its version from Gradle, so the two must agree.
# Checked here, before a build is spent on it.
if [[ "${NATIVE_WORKFLOW:-managed}" == "generic" ]]; then
  grep -Eq "versionName \"${version//./\\.}\"" android/app/build.gradle \
    || { echo "versionName in ${APP_DIR:-.}/android/app/build.gradle is not $version" >&2; exit 1; }
fi

BUCKET="${R2_BUCKET:?}"
PREFIX="$APP_SLUG"
MANIFEST_URL="$(sed -n 's/^EXPO_PUBLIC_UPDATE_MANIFEST_URL=//p' .env.production | tr -d '\r')"
PUBLIC_URL="${MANIFEST_URL%/latest.json}"
[[ "$PUBLIC_URL" == */"$PREFIX" ]] || { echo "EXPO_PUBLIC_UPDATE_MANIFEST_URL must end with /$PREFIX/latest.json" >&2; exit 1; }

export AWS_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY" AWS_DEFAULT_REGION=auto
export AWS_ENDPOINT_URL_S3="${R2_ENDPOINT:?}"
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

EAS="npx --yes eas-cli@${EAS_CLI_VERSION:-28.5.0}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# An app with a committed android/ folder is resolved as generic, so its own native files count.
# Those files have to be brought in step with app.json first, or the fingerprint is stale.
if [[ "${NATIVE_WORKFLOW:-managed}" == "generic" ]]; then
  npx expo-updates configuration:syncnative --platform android --workflow generic >&2
fi
runtime="$(npx expo-updates runtimeversion:resolve --platform android --workflow "${NATIVE_WORKFLOW:-managed}" | jq -er .runtimeVersion)"

status="$(curl -sSL --retry 3 -o "$work/current.json" -w '%{http_code}' "$MANIFEST_URL")"
case "$status" in
  200) released_runtime="$(jq -er .runtimeVersion "$work/current.json")"
       released_apk="$PREFIX/apks/$(jq -r '.apkUrl // "" | split("/") | last' "$work/current.json")" ;;
  403|404) released_runtime="" ;;
  *) echo "Could not read the current release (HTTP $status)" >&2; exit 1 ;;
esac

# The mail shows the app's icon from the bucket, so it is refreshed on every run.
"$pipeline_dir/publish-icon.sh" "$BUCKET" "$PREFIX" || true
echo "icon_url=$PUBLIC_URL/icon.png" >> "${GITHUB_OUTPUT:-/dev/null}"

echo "Native fingerprint: $runtime"
echo "Released fingerprint: ${released_runtime:-none}"

if [[ "$runtime" == "$released_runtime" && "${FORCE_BUILD:-false}" != "true" ]]; then
  $EAS update --branch production --platform android --message "$GITHUB_REF_NAME" --non-interactive
  echo "Published an over-the-air update for $GITHUB_REF_NAME." >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
  echo "kind=update" >> "${GITHUB_OUTPUT:-/dev/null}"
  exit 0
fi

# Keep this app's prefix under its size cap before adding another APK to it.
"$pipeline_dir/prune-r2-apks.sh" "$BUCKET" "$PREFIX" "${PREFIX_SIZE_LIMIT:-$((300 * 1024 * 1024))}" "${released_apk:-}"

# Re-running a failed publish reuses the finished build of the same commit instead of spending quota on another.
echo '[]' > "$work/build.json"
if [[ "${FORCE_BUILD:-false}" != "true" ]]; then
  $EAS build:list --platform android --build-profile production --status finished --git-commit-hash "$GITHUB_SHA" \
    --limit 1 --json --non-interactive > "$work/build.json"
fi
if [[ "$(jq length "$work/build.json")" == "0" ]]; then
  $EAS build --platform android --profile production --non-interactive --json > "$work/build.json"
fi

build_runtime="$(jq -er '.[0].runtimeVersion // .[0].runtime.version' "$work/build.json")"
built_version="$(jq -er '.[0].appVersion' "$work/build.json")"
build="$(jq -er '.[0].appBuildVersion | tonumber' "$work/build.json")"
artifact="$(jq -er '.[0].artifacts.applicationArchiveUrl // .[0].artifacts.buildUrl' "$work/build.json")"

if [[ "$build_runtime" != "$runtime" ]]; then
  echo "The APK has fingerprint $build_runtime but this commit has $runtime, so it was not published." >&2
  exit 1
fi
if [[ "$built_version" != "$version" ]]; then
  echo "The APK is version $built_version but the tag is $GITHUB_REF_NAME, so it was not published." >&2
  exit 1
fi

name="$PREFIX-$version-$build.apk"
curl -fsSL --retry 3 -o "$work/$name" "$artifact"

# Release notes are optional: without a file, the tag's own message is used.
if [[ -f release-notes.txt ]]; then
  notes_file="release-notes.txt"
else
  notes_file="$work/notes.txt"
  git -C "$repo_root" tag -l --format='%(contents)' "$GITHUB_REF_NAME" > "$notes_file" 2>/dev/null || : > "$notes_file"
fi

jq -n --arg version "$version" --argjson build "$build" --arg runtimeVersion "$runtime" \
  --rawfile notes "$notes_file" --arg apkUrl "$PUBLIC_URL/apks/$name" \
  '{version: $version, build: $build, runtimeVersion: $runtimeVersion, notes: ($notes | rtrimstr("\n")), apkUrl: $apkUrl}' \
  > "$work/latest.json"

# The manifest goes last, so phones never see a version whose APK is not there yet.
aws s3 cp "$work/$name" "s3://$BUCKET/$PREFIX/apks/$name" --no-progress \
  --content-type application/vnd.android.package-archive --cache-control "public, max-age=31536000, immutable"
aws s3 cp "$work/latest.json" "s3://$BUCKET/$PREFIX/latest.json" --no-progress \
  --content-type application/json --cache-control "public, max-age=60"
echo "Published $version (build $build): $PUBLIC_URL/apks/$name" >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"

# Passed on to the download page and the notification mail.
{
  printf '%s\n' "kind=apk" "version=$version" "build=$build" "apk_url=$PUBLIC_URL/apks/$name" \
    "apk_bytes=$(stat -c %s "$work/$name")"
  printf 'notes<<RELEASE_NOTES_EOF\n'
  grep -v '^RELEASE_NOTES_EOF$' "$notes_file"
  printf '\nRELEASE_NOTES_EOF\n'
} >> "${GITHUB_OUTPUT:-/dev/null}"
