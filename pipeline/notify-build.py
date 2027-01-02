#!/usr/bin/env python3
"""Composes and sends the mail that reports the result of a release run.

Every value arrives in the environment; see pipeline/README.md for the list.

Who it goes to:
  RELEASE_EMAIL_TO             always, success and failure alike. Yours.
  RELEASE_EMAIL_TO_ON_SUCCESS  only when a release succeeded. The app's users.

How it is sent, whichever is configured:
  SMTP_HOST + SMTP_USER + SMTP_PASSWORD   any mailbox, including Gmail with an app password
  RESEND_API_KEY                          Resend's API

With neither, or with no recipient, the mail is skipped and the run still passes.
"""

from __future__ import annotations

import json
import os
import re
import smtplib
import ssl
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from email.utils import formataddr, parseaddr
from html import escape

RESEND_URL = "https://api.resend.com/emails"

SUCCESS = {"pill": "#047857", "pill_bg": "#ecfdf5", "rule": "#d1fae5"}
FAILURE = {"pill": "#b91c1c", "pill_bg": "#fef2f2", "rule": "#fee2e2"}


def env(name: str, default: str = "") -> str:
    return (os.environ.get(name) or default).strip()


def summary(line: str) -> None:
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as handle:
            handle.write(line + "\n")
    else:
        print(line)


def local_now() -> str:
    offset = env("DISPLAY_UTC_OFFSET", "+05:30")
    sign = -1 if offset.startswith("-") else 1
    hours, _, minutes = offset.lstrip("+-").partition(":")
    zone = timezone(sign * timedelta(hours=int(hours), minutes=int(minutes or 0)))
    stamp = datetime.now(zone)
    hour = stamp.hour % 12 or 12
    label = env("DISPLAY_TZ_LABEL", "IST")
    return f"{stamp.day} {stamp:%B %Y}, {hour}:{stamp:%M} {stamp:%p} {label}".strip()


def human_size(raw: str) -> str:
    try:
        return f"{round(int(raw) / 1048576)} MB"
    except (TypeError, ValueError):
        return ""


def note_items(notes: str) -> list[str]:
    """Release notes as a list: blank-line separated blocks, or already-bulleted lines."""
    text = notes.strip()
    if not text:
        return []
    lines = [line.strip() for line in text.splitlines()]
    if any(re.match(r"^[-*\u2022]\s+", line) for line in lines):
        return [re.sub(r"^[-*\u2022]\s+", "", line) for line in lines if line]
    return [re.sub(r"\s+", " ", block.strip()) for block in re.split(r"\n\s*\n", text) if block.strip()]


def detail_rows(pairs: list[tuple[str, str]]) -> str:
    cells = []
    for label, value in pairs:
        if not value:
            continue
        cells.append(
            '<td width="50%" style="padding:0 0 14px;vertical-align:top">'
            f'<div style="font:600 11px/1.4 -apple-system,\'Segoe UI\',Roboto,sans-serif;'
            f'color:#94a3b8;letter-spacing:.06em;text-transform:uppercase">{escape(label)}</div>'
            f'<div style="font:500 15px/1.5 -apple-system,\'Segoe UI\',Roboto,sans-serif;'
            f'color:#0f172a">{value}</div></td>'
        )
    rows, pair = [], []
    for cell in cells:
        pair.append(cell)
        if len(pair) == 2:
            rows.append("<tr>" + "".join(pair) + "</tr>")
            pair = []
    if pair:
        rows.append("<tr>" + pair[0] + '<td width="50%"></td></tr>')
    if not rows:
        return ""
    return (
        '<table width="100%" cellpadding="0" cellspacing="0" role="presentation"'
        ' style="margin:4px 0 8px">' + "".join(rows) + "</table>"
    )


def button(href: str, label: str) -> str:
    return (
        f'<a href="{escape(href, quote=True)}" style="display:inline-block;background:#2563eb;'
        "color:#ffffff;text-decoration:none;font:600 15px/1 -apple-system,'Segoe UI',Roboto,"
        'sans-serif;padding:15px 28px;border-radius:10px">' + escape(label) + "</a>"
    )


def quiet_link(href: str, label: str) -> str:
    return f'<a href="{escape(href, quote=True)}" style="color:#2563eb;text-decoration:none">{escape(label)}</a>'


def build_mail(for_users: bool = False) -> tuple[str, str, str]:
    """for_users drops the build plumbing: tag, commit, run link and the sender line."""
    ok = env("STATUS", "success") == "success"
    theme = SUCCESS if ok else FAILURE
    app = env("APP_NAME") or env("APP_SLUG") or "App"
    version = env("VERSION")
    build = env("BUILD")
    kind = env("KIND", "apk")
    apk_url = env("APK_URL")
    archive_url = env("ARCHIVE_URL")
    run_url = env("RUN_URL")
    icon_url = env("ICON_URL")
    sha = env("SHA")[:7]
    size = human_size(env("APK_BYTES"))

    if not ok:
        pill = "Failed"
        subject = f"{app} {version} — release failed"
        headline = "Nothing was published."
        blurb = env("FAILED_STEP") and f"The run stopped at {env('FAILED_STEP')}." or "The run stopped."
    elif kind == "update":
        pill = "Update published"
        subject = f"{app} {version} — over-the-air update published"
        headline = "The update is live."
        blurb = "There is no new APK to install. Phones pick this up on their next cold start."
    else:
        pill = "APK published"
        subject = f"{app} {version} (build {build}) is ready to install"
        headline = "The build finished."
        blurb = "The APK is published and the in-app update check is already offering it."

    logo = ""
    if icon_url:
        logo = (
            f'<img src="{escape(icon_url, quote=True)}" width="48" height="48" alt=""'
            ' style="display:block;width:48px;height:48px;border-radius:11px;border:0"></td>'
            '<td style="padding-left:14px;vertical-align:middle">'
        )

    rows = detail_rows(
        [
            ("Version", escape(version)),
            ("Build", escape(build) if build else ""),
            ("Download size", escape(size)),
            ("Tag", "" if for_users else f'<span style="font-family:ui-monospace,Menlo,monospace">{escape(env("TAG"))}</span>'),
            ("Commit", "" if for_users or not sha else f'<span style="font-family:ui-monospace,Menlo,monospace">{escape(sha)}</span>'),
            ("Released", escape(local_now())),
        ]
    )

    items = note_items(env("NOTES"))
    notes_block = ""
    if items:
        entries = "".join(
            '<li style="margin:0 0 10px;padding:0">' + escape(item) + "</li>" for item in items
        )
        notes_block = (
            f'<div style="border-top:1px solid {theme["rule"]};margin:20px 0 0;padding:20px 0 0">'
            '<div style="font:600 11px/1.4 -apple-system,\'Segoe UI\',Roboto,sans-serif;color:#94a3b8;'
            'letter-spacing:.06em;text-transform:uppercase;margin:0 0 12px">What&rsquo;s new</div>'
            '<ul style="margin:0;padding:0 0 0 20px;font:400 15px/1.6 -apple-system,\'Segoe UI\','
            f'Roboto,sans-serif;color:#334155">{entries}</ul></div>'
        )

    actions = ""
    if apk_url:
        actions = f'<div style="margin:22px 0 0">{button(apk_url, "Download the APK")}</div>'
    elif not ok and run_url:
        actions = f'<div style="margin:22px 0 0">{button(run_url, "Open the failed run")}</div>'

    links = [] if for_users else [
        quiet_link(archive_url, "Archived release") if archive_url else "",
        quiet_link(run_url, "Workflow run") if run_url else "",
    ]
    links_row = " &nbsp;·&nbsp; ".join(link for link in links if link)

    footer = (
        "Sideloading shows a Play Protect warning: tap <em>More details</em>, then "
        "<em>Install anyway</em>. An existing install updates in place, without losing data."
        if apk_url
        else ""
    )

    sender_line = ""
    if not for_users:
        sender_line = (
            '<p style="max-width:600px;margin:16px auto 0;font:400 12px/1.6 '
            "-apple-system,'Segoe UI',Roboto,sans-serif;color:#94a3b8;text-align:center\">"
            f"Sent by the release workflow in {escape(env('GITHUB_REPOSITORY'))}.</p>"
        )
    preheader = f"{headline} {blurb}"
    html = f"""<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<meta name="color-scheme" content="light only"></head>
<body style="margin:0;padding:0;background:#eef1f5">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">{escape(preheader)}</div>
<table width="100%" cellpadding="0" cellspacing="0" role="presentation" style="background:#eef1f5;padding:28px 12px">
<tr><td align="center">
<table width="100%" cellpadding="0" cellspacing="0" role="presentation" style="max-width:600px;background:#ffffff;border-radius:16px;overflow:hidden;box-shadow:0 1px 3px rgba(15,23,42,.08)">
  <tr><td style="padding:24px 28px 0">
    <table cellpadding="0" cellspacing="0" role="presentation"><tr><td style="vertical-align:middle">{logo}
      <div style="font:600 19px/1.3 -apple-system,'Segoe UI',Roboto,sans-serif;color:#0f172a">{escape(app)} {escape(version)}</div>
      <div style="margin-top:6px"><span style="display:inline-block;background:{theme['pill_bg']};color:{theme['pill']};font:600 11px/1 -apple-system,'Segoe UI',Roboto,sans-serif;letter-spacing:.06em;text-transform:uppercase;padding:6px 10px;border-radius:999px">{escape(pill)}</span></div>
    </td></tr></table>
  </td></tr>
  <tr><td style="padding:20px 28px 28px">
    <p style="margin:0 0 4px;font:600 17px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;color:#0f172a">{escape(headline)}</p>
    <p style="margin:0 0 20px;font:400 15px/1.6 -apple-system,'Segoe UI',Roboto,sans-serif;color:#475569">{escape(blurb)}</p>
    {rows}
    {notes_block}
    {actions}
    {f'<p style="margin:18px 0 0;font:400 13px/1.6 -apple-system,&quot;Segoe UI&quot;,Roboto,sans-serif;color:#64748b">{links_row}</p>' if links_row else ''}
    {f'<p style="margin:18px 0 0;padding:14px 16px;background:#f8fafc;border-radius:10px;font:400 13px/1.6 -apple-system,&quot;Segoe UI&quot;,Roboto,sans-serif;color:#64748b">{footer}</p>' if footer else ''}
  </td></tr>
</table>
{sender_line}
</td></tr></table>
</body></html>"""

    plain = [f"{app} {version} — {pill}", "", headline, blurb, ""]
    facts = [("Version", version), ("Build", build), ("Size", size)]
    if not for_users:
        facts += [("Tag", env("TAG")), ("Commit", sha)]
    for label, value in facts:
        if value:
            plain.append(f"{label}: {value}")
    if items:
        plain += ["", "What's new:"] + [f"- {item}" for item in items]
    if apk_url:
        plain += ["", f"Download: {apk_url}"]
    if archive_url and not for_users:
        plain.append(f"Archived release: {archive_url}")
    if run_url and not for_users:
        plain.append(f"Workflow run: {run_url}")

    return subject, html, "\n".join(plain)


def addresses(name: str) -> list[str]:
    return [piece.strip() for piece in env(name).split(",") if piece.strip()]


def send_over_smtp(sender: str, to: list[str], subject: str, html: str, text: str) -> None:
    message = EmailMessage()
    message["From"] = sender
    message["To"] = ", ".join(to)
    message["Subject"] = subject
    message.set_content(text)
    message.add_alternative(html, subtype="html")

    host = env("SMTP_HOST")
    port = int(env("SMTP_PORT", "587"))
    context = ssl.create_default_context()
    if port == 465:
        with smtplib.SMTP_SSL(host, port, context=context, timeout=30) as server:
            server.login(env("SMTP_USER"), os.environ["SMTP_PASSWORD"])
            server.send_message(message)
        return
    with smtplib.SMTP(host, port, timeout=30) as server:
        server.starttls(context=context)
        server.login(env("SMTP_USER"), os.environ["SMTP_PASSWORD"])
        server.send_message(message)


def send_over_resend(sender: str, to: list[str], subject: str, html: str, text: str) -> None:
    body = json.dumps({"from": sender, "to": to, "subject": subject, "html": html, "text": text}).encode()
    request = urllib.request.Request(
        RESEND_URL,
        data=body,
        headers={"Authorization": f"Bearer {env('RESEND_API_KEY')}", "Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        response.read()


def main() -> int:
    ok = env("STATUS", "success") == "success"
    mine = addresses("RELEASE_EMAIL_TO")
    # Users hear about a release that worked, and get the version without the plumbing.
    # A failure is yours alone.
    users = [a for a in addresses("RELEASE_EMAIL_TO_ON_SUCCESS") if ok and a not in mine]
    subject, html, text = build_mail()

    preview = os.environ.get("MAIL_PREVIEW_PATH")
    if preview:
        with open(preview, "w", encoding="utf-8") as handle:
            handle.write(html)
        if users:
            with open(preview.replace(".html", "-users.html"), "w", encoding="utf-8") as handle:
                handle.write(build_mail(for_users=True)[1])
        print(subject)
        print("to: " + ", ".join(mine) + (" | users: " + ", ".join(users) if users else ""))

    over_smtp = bool(env("SMTP_HOST") and env("SMTP_USER") and os.environ.get("SMTP_PASSWORD"))
    over_resend = bool(env("RESEND_API_KEY"))
    if preview and not (over_smtp or over_resend):
        return 0
    if not (over_smtp or over_resend):
        summary("ℹ️ No build mail was sent: set SMTP_HOST, SMTP_USER and SMTP_PASSWORD, or RESEND_API_KEY.")
        return 0
    if not mine and not users:
        summary("ℹ️ No build mail was sent: set the RELEASE_EMAIL_TO secret.")
        return 0

    name, address = parseaddr(env("RELEASE_EMAIL_FROM"))
    if not address:
        address = env("SMTP_USER") if over_smtp else "onboarding@resend.dev"
        name = f"{env('APP_NAME') or 'Android'} Builds"
    sender = formataddr((name, address))

    send = send_over_smtp if over_smtp else send_over_resend
    rounds = [(mine, (subject, html, text))]
    if users:
        rounds.append((users, build_mail(for_users=True)))

    try:
        for recipients, (line, body_html, body_text) in rounds:
            if not recipients:
                continue
            send(sender, recipients, line, body_html, body_text)
            summary(f'📧 Mailed "{line}" to {len(recipients)} address(es).')
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")[:400]
        summary(f"⚠️ The build mail was not sent (HTTP {error.code}): {detail}")
    except (OSError, smtplib.SMTPException) as error:
        summary(f"⚠️ The build mail was not sent: {error}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
