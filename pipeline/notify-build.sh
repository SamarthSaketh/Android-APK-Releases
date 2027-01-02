#!/usr/bin/env bash
# Mails the result of a release run. Shared by every app.
#
#   STATUS            success | failure
#   APP_NAME          display name, e.g. CloudSentinel
#   KIND              apk | update        (what the run published)
#   VERSION BUILD     version name and build number
#   APK_URL APK_BYTES direct download and its size
#   NOTES             release notes, as plain text
#   TAG SHA RUN_URL   where it came from
#   ARCHIVE_URL       GitHub release holding the same APK, if it was published there
#   FAILED_STEP       short reason, for a failure mail
#
# Needs RESEND_API_KEY and RELEASE_EMAIL_TO. Without them the run is not failed:
# the mail is skipped and the reason is put in the run summary.
set -euo pipefail

say() { echo "$1" >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"; }

if [[ -z "${RESEND_API_KEY:-}" || -z "${RELEASE_EMAIL_TO:-}" ]]; then
  say "ℹ️ No build mail was sent: set the RESEND_API_KEY secret and the RELEASE_EMAIL_TO secret."
  exit 0
fi

status="${STATUS:-success}"
app="${APP_NAME:?}"
version="${VERSION:-}"
build="${BUILD:-}"
when="$(TZ="${DISPLAY_TZ:-Asia/Kolkata}" date '+%-d %B %Y, %-I:%M %p %Z')"

if [[ -n "${APK_BYTES:-}" ]]; then
  size="$(awk -v b="$APK_BYTES" 'BEGIN { printf "%.0f MB", b / 1048576 }')"
else
  size=""
fi

if [[ "$status" == "success" ]]; then
  if [[ "${KIND:-apk}" == "update" ]]; then
    subject="$app $version — over-the-air update published"
    headline="The update went out. Phones pick it up on their next cold start; there is no new APK to install."
  else
    subject="$app $version (build $build) is ready to install"
    headline="The APK finished building and is published."
  fi
  accent="#0f172a"
else
  subject="$app $version — release failed"
  headline="The release run stopped${FAILED_STEP:+ at $FAILED_STEP}. Nothing was published."
  accent="#7f1d1d"
fi

# Every value is escaped by jq, so release notes can hold any characters.
html="$(jq -rn \
  --arg app "$app" --arg version "$version" --arg build "$build" --arg when "$when" \
  --arg headline "$headline" --arg accent "$accent" --arg size "$size" \
  --arg notes "${NOTES:-}" --arg apk "${APK_URL:-}" --arg archive "${ARCHIVE_URL:-}" \
  --arg tag "${TAG:-}" --arg sha "${SHA:-}" --arg run "${RUN_URL:-}" --arg repo "${GITHUB_REPOSITORY:-}" '
  def row($k; $v): if $v == "" then "" else
    "<tr><td style=\"padding-right:18px;color:#6b7280\">" + $k + "</td><td>" + ($v | @html) + "</td></tr>" end;
  "<!doctype html><html><body style=\"margin:0;background:#eef1f5;padding:24px\">"
  + "<table width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" style=\"max-width:620px;margin:0 auto;background:#ffffff;border-radius:12px;overflow:hidden\">"
  + "<tr><td style=\"background:" + $accent + ";padding:20px 24px\">"
  + "<div style=\"color:#ffffff;font:600 18px/1.3 -apple-system,Segoe UI,Roboto,sans-serif\">" + (($app + " " + $version) | @html) + "</div>"
  + "<div style=\"color:#94a3b8;font:400 13px/1.6 -apple-system,Segoe UI,Roboto,sans-serif\">"
  + ((if $build == "" then "Android" else "Build " + $build + " · Android" end + " · " + $when) | @html) + "</div></td></tr>"
  + "<tr><td style=\"padding:24px\">"
  + "<p style=\"margin:0 0 16px;font:400 15px/1.6 -apple-system,Segoe UI,Roboto,sans-serif;color:#111827\">" + ($headline | @html) + "</p>"
  + "<table cellpadding=\"0\" cellspacing=\"0\" style=\"margin:0 0 20px;font:400 14px/1.8 -apple-system,Segoe UI,Roboto,sans-serif;color:#374151\">"
  + row("Version"; (if $build == "" then $version else $version + " (build " + $build + ")" end))
  + row("Size"; $size) + row("Tag"; $tag) + "</table>"
  + (if $notes == "" then "" else
      "<div style=\"font:600 13px/1.6 -apple-system,Segoe UI,Roboto,sans-serif;color:#6b7280;text-transform:uppercase;letter-spacing:.04em;margin:0 0 8px\">What'"'"'s new</div>"
      + "<div style=\"font:400 14px/1.7 -apple-system,Segoe UI,Roboto,sans-serif;color:#374151;margin:0 0 24px;white-space:pre-line\">"
      + ($notes | @html) + "</div>" end)
  + (if $apk == "" then "" else
      "<a href=\"" + ($apk | @html) + "\" style=\"display:inline-block;background:#2563eb;color:#ffffff;text-decoration:none;font:600 15px/1 -apple-system,Segoe UI,Roboto,sans-serif;padding:14px 26px;border-radius:8px\">Download the APK</a>" end)
  + "<p style=\"margin:18px 0 0;font:400 13px/1.6 -apple-system,Segoe UI,Roboto,sans-serif;color:#6b7280\">"
  + (if $archive == "" then "" else "Also archived in <a href=\"" + ($archive | @html) + "\" style=\"color:#2563eb\">Android-APK-Releases</a>.<br>" end)
  + (if $sha == "" then "" else "Built from <span style=\"font-family:ui-monospace,Menlo,monospace\">" + ($sha[0:7] | @html) + "</span>" end)
  + (if $run == "" then "" else " · <a href=\"" + ($run | @html) + "\" style=\"color:#2563eb\">workflow run</a>" end)
  + "</p></td></tr></table>"
  + "<p style=\"max-width:620px;margin:14px auto 0;font:400 12px/1.6 -apple-system,Segoe UI,Roboto,sans-serif;color:#94a3b8;text-align:center\">"
  + ("Sent by the release workflow in " + $repo + "." | @html) + "</p></body></html>"
')"

# RELEASE_EMAIL_TO may hold several addresses, separated by commas.
payload="$(jq -n \
  --arg from "${RELEASE_EMAIL_FROM:-$app Builds <onboarding@resend.dev>}" \
  --arg to "$RELEASE_EMAIL_TO" --arg subject "$subject" --arg html "$html" \
  '{from: $from, to: ($to | split(",") | map(ltrimstr(" ") | rtrimstr(" ")) | map(select(length > 0))), subject: $subject, html: $html}')"

code="$(printf '%s' "$payload" | curl -sS -o /tmp/resend.json -w '%{http_code}' \
  -X POST https://api.resend.com/emails \
  -H "Authorization: Bearer $RESEND_API_KEY" -H "Content-Type: application/json" --data @-)"

if [[ "$code" == "200" ]]; then
  say "📧 Mailed \"$subject\"."
else
  say "⚠️ The build mail was not sent (HTTP $code): $(jq -r '.message // .name // "no reason given"' /tmp/resend.json 2>/dev/null)"
fi
