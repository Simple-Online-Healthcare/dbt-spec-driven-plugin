#!/usr/bin/env python3
"""Post an automation run report to a Microsoft Teams channel.

Reads a JSON report on stdin and posts it as an Adaptive Card to the
Workflows webhook in $TEAMS_WEBHOOK_URL:

    {"title": "...", "lines": ["...", "..."], "links": [{"title": "...", "url": "..."}]}

If TEAMS_WEBHOOK_URL isn't set, it prints a note and exits 0, so automations
registered without Teams keep working. Never prints the webhook URL.
"""
import json
import os
import sys
import urllib.error
import urllib.request

url = os.environ.get("TEAMS_WEBHOOK_URL")
if not url:
    print("TEAMS_WEBHOOK_URL not set; skipping Teams post")
    sys.exit(0)

report = json.load(sys.stdin)
body = [{"type": "TextBlock", "text": report["title"], "weight": "Bolder", "size": "Medium", "wrap": True}]
for line in report.get("lines", []):
    body.append({"type": "TextBlock", "text": f"- {line}", "wrap": True, "spacing": "Small"})

card = {"type": "AdaptiveCard", "$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "version": "1.4", "body": body}
actions = [{"type": "Action.OpenUrl", "title": l["title"], "url": l["url"]} for l in report.get("links", [])]
if actions:
    card["actions"] = actions

payload = {"type": "message", "attachments": [{"contentType": "application/vnd.microsoft.card.adaptive", "content": card}]}
req = urllib.request.Request(url, data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"}, method="POST")
try:
    with urllib.request.urlopen(req, timeout=30) as resp:
        print("Teams post: HTTP", resp.status)
except urllib.error.HTTPError as e:
    print("Teams post failed: HTTP", e.code, e.read().decode(errors="replace")[:300])
    sys.exit(1)
