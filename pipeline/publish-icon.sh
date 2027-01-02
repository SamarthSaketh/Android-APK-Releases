#!/usr/bin/env bash
# Uploads the app's launcher icon to its folder in the shared R2 bucket, so the build
# mail can show it without carrying an attachment. Scaled down first: the source icons
# are around a megabyte, which no mail client needs.
#
# Usage: publish-icon.sh <bucket> <prefix>   (run from the folder holding app.json)
# Prints nothing on success; never fails the release.
set -uo pipefail

bucket="${1:?bucket}"
prefix="${2:?prefix}"
size="${ICON_PIXELS:-144}"

source_icon="$(jq -r '.expo.icon // .expo.android.adaptiveIcon.foregroundImage // empty' app.json)"
source_icon="${source_icon#./}"
if [[ -z "$source_icon" || ! -f "$source_icon" ]]; then
  echo "No launcher icon found in app.json, so the mail will have no logo." >&2
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
out="$work/icon.png"

if command -v magick > /dev/null; then
  magick "$source_icon" -resize "${size}x${size}" -strip "$out"
elif command -v convert > /dev/null; then
  convert "$source_icon" -resize "${size}x${size}" -strip "$out"
elif python3 -c "import PIL" 2> /dev/null; then
  python3 - "$source_icon" "$out" "$size" <<'PYEOF'
import sys
from PIL import Image
source, target, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
image = Image.open(source).convert("RGBA")
image.thumbnail((size, size), Image.LANCZOS)
image.save(target, "PNG", optimize=True)
PYEOF
else
  cp "$source_icon" "$out"
fi

aws s3 cp "$out" "s3://$bucket/$prefix/icon.png" --no-progress \
  --content-type image/png --cache-control "public, max-age=604800" \
  || echo "The icon could not be uploaded; the mail will have no logo." >&2
