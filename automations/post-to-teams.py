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

# Teams rejects messages over ~28 KB; leave headroom for the part suffix.
MAX_BYTES = 26000
MAX_LINE_CHARS = 2000


def build_payload(title, blocks, actions):
    body = [{"type": "TextBlock", "text": title, "weight": "Bolder", "size": "Medium", "wrap": True}] + blocks
    card = {"type": "AdaptiveCard", "$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "version": "1.4", "body": body}
    if actions:
        card["actions"] = actions
    return {"type": "message", "attachments": [{"contentType": "application/vnd.microsoft.card.adaptive", "content": card}]}


def size(payload):
    return len(json.dumps(payload).encode())


report = json.load(sys.stdin)
title = report["title"]
blocks = [{"type": "TextBlock", "text": f"- {line}"[:MAX_LINE_CHARS], "wrap": True, "spacing": "Small"} for line in report.get("lines", [])]
actions = [{"type": "Action.OpenUrl", "title": l["title"], "url": l["url"]} for l in report.get("links", [])]

if size(build_payload(title, blocks, actions)) <= MAX_BYTES:
    parts = [(blocks, actions)]
else:
    # Pack lines, then links, into as many cards as needed.
    parts, cur_blocks, cur_actions = [], [], []
    for kind, item in [("b", b) for b in blocks] + [("a", a) for a in actions]:
        nb = cur_blocks + [item] if kind == "b" else cur_blocks
        na = cur_actions + [item] if kind == "a" else cur_actions
        if (cur_blocks or cur_actions) and size(build_payload(title, nb, na)) > MAX_BYTES:
            parts.append((cur_blocks, cur_actions))
            cur_blocks, cur_actions = ([item], []) if kind == "b" else ([], [item])
        else:
            cur_blocks, cur_actions = nb, na
    parts.append((cur_blocks, cur_actions))

failed = False
for i, (part_blocks, part_actions) in enumerate(parts, 1):
    part_title = title if len(parts) == 1 else f"{title} ({i}/{len(parts)})"
    payload = build_payload(part_title, part_blocks, part_actions)
    req = urllib.request.Request(url, data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            print(f"Teams post {i}/{len(parts)}: HTTP", resp.status)
    except urllib.error.HTTPError as e:
        print(f"Teams post {i}/{len(parts)} failed: HTTP", e.code, e.read().decode(errors="replace")[:300])
        failed = True
if failed:
    sys.exit(1)
