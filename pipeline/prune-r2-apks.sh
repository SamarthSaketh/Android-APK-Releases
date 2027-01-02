#!/usr/bin/env bash
# Keeps one app's prefix in the shared R2 bucket under a size cap by deleting its oldest APKs.
# Usage: prune-r2-apks.sh <bucket> <prefix> <limit-bytes> [key-to-keep ...]
# Only ever touches <prefix>/apks/*.apk. latest.json, and any key named as one to keep, stay.
set -euo pipefail

bucket="${1:?bucket}"
prefix="${2:?prefix}"
limit="${3:?limit in bytes}"
shift 3
keep=("$@")

say() { echo "$1" >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"; }
mb() { awk -v b="$1" 'BEGIN { printf "%.1f MB", b / 1048576 }'; }

size_of_prefix() {
  # Summed here rather than with the CLI's sum(), which errors on an empty prefix.
  aws s3api list-objects-v2 --bucket "$bucket" --prefix "$prefix/" \
    --query 'Contents[].Size' --output text \
    | tr '\t' '\n' | awk 'BEGIN { total = 0 } /^[0-9]+$/ { total += $1 } END { printf "%d", total }'
}

before="$(size_of_prefix)"
echo "$prefix/ holds $(mb "$before") of a $(mb "$limit") limit."
if (( before <= limit )); then
  exit 0
fi

# Newest first, so the first line is the release that must survive.
mapfile -t apks < <(aws s3api list-objects-v2 --bucket "$bucket" --prefix "$prefix/apks/" \
  --query 'reverse(sort_by(Contents[?ends_with(Key, `.apk`)], &LastModified))[].Key' --output text \
  | tr '\t' '\n' | sed '/^$/d')

keep+=("${apks[0]:-}")
doomed=()
for key in "${apks[@]:1}"; do
  for kept in "${keep[@]}"; do
    [[ "$key" == "$kept" ]] && continue 2
  done
  doomed+=("$key")
done

if (( ${#doomed[@]} == 0 )); then
  say "⚠️ $prefix/ is $(mb "$before"), over its $(mb "$limit") limit, but every APK in it is still in use. Nothing was deleted."
  exit 0
fi

for key in "${doomed[@]}"; do
  aws s3api delete-object --bucket "$bucket" --key "$key" > /dev/null
done

after="$(size_of_prefix)"
say "⚠️ $prefix/ was over its $(mb "$limit") limit, so ${#doomed[@]} old APK(s) were deleted before this build:"
for key in "${doomed[@]}"; do say "- \`$key\`"; done
say "$prefix/ went from $(mb "$before") to $(mb "$after"). \`$prefix/latest.json\` and \`${apks[0]}\` were kept."
