# WebhookMux

A small macOS app that listens locally for one webhook and fans it out to several
destinations. Built for Ping Uptime Monitor's single webhook slot, but generic: named
routes, per-route destinations, Keychain-backed secrets, and a user-domain launchd
listener. No hosted service, no accounts, no sudo.

Repo: `git@orangepi:vds/WebhookMux.git` (private).

## What it does

- The always-on model is a **user-domain launchd listener**, not a menu bar app.
  Login item label: `local.vds.WebhookMux.listener`. Plist:
  `~/Library/LaunchAgents/local.vds.WebhookMux.listener.plist`. Program:
  `/Applications/WebhookMux.app/Contents/MacOS/WebhookMux --listen --config "/Users/user/Library/Application Support/WebhookMux/config.json"`.
  `RunAtLoad` and `KeepAlive` are true.
- The SwiftUI GUI does **not** listen; it is for configuration. Send Test Event
  fails with connection refused if only the GUI is open.
- Listener binds `127.0.0.1:8789` by default (configurable; non-loopback is opt-in).
- `POST /ping` (optionally `GET` per route) accepts form-urlencoded or JSON bodies.
- Responds `202 Accepted` with a delivery ID immediately, then fans out concurrently.
- Destinations support literal values, `$VAR` substitutions from the incoming body,
  and `{{secret:alias}}` Keychain lookups; `passthrough`, `fields`, or `json` bodies.
  Passthrough forwards the raw incoming body and content type; 0 fields / 0 headers
  is correct and still delivers the full message.
- `resolveValue` looks up `variables[name]` case-sensitively; missing vars become
  empty (Pushover returns HTTP 400 if `message` is empty). `Destination.id` is the
  destination name — two destinations cannot share a name.
- Bounded retries (2 by default) on transport errors, 429 and 5xx, with backoff.
- Capped, redacted JSONL delivery log (last 200 attempts) at
  `~/Library/Application Support/WebhookMux/deliveries.jsonl`. Secrets never appear in
  config, logs, stdout/stderr, or git.
- SwiftUI management app with Routes / Secrets / Agent / About panes. The destination
  row leading icon toggles Enabled; the DestinationEditor Enabled switch still works.

## Build and test

Requires Xcode 27 (or later) with Swift 6 language mode. No Python, no SPM
dependencies, no sudo.

```bash
xcrun xcprojformatter --update WebhookMux.xcodeproj   # after editing project.xcproj
swift Scripts/make_icon.swift                         # regenerate AppIcon.appiconset
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' build
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' -only-testing:WebhookMuxTests test
```

Builds are stamped from git (`YYYY.M.D (YYYYMMDDNN, shortsha)`) by the
`Inject Git Version` phase and shown in About. `project.xcproj` (Xcode 27 JSON) is the
source of truth; `xcuserdata/` is never committed.

## Install / run

App Sandbox is **off**. `CODE_SIGNING_ALLOWED` is `NO` in the Xcode project; Release
installs are signed after the fact with `Apple Development: Vernon STINEBAKER (5UA94R9MZH)`,
team `KM3W5N4WXF`, hardened runtime, identifier `local.vds.WebhookMux`. Copy the app
with `ditto`, never `cp -R`. Verify with `codesign --verify --deep --strict`. The
existing recipe is `~/harness-tasks/c100-webhook-mux-reinstall.sh`. After replacing
`/Applications/WebhookMux.app`, kickstart the listener and do not leave it down:

```bash
launchctl kickstart -k gui/$(id -u)/local.vds.WebhookMux.listener
```

The installed listener is the always-on process:

```bash
/Applications/WebhookMux.app/Contents/MacOS/WebhookMux --listen \
  --config "$HOME/Library/Application Support/WebhookMux/config.json"
# Optional for isolated local verification:
#   --log /tmp/wm-e2e/deliveries.jsonl
```

Do not boot out, unload, or uninstall the mux listener or the companion
`local.vds.WebhookMux.alertinbox` login item unless you intend to stop delivery.

After an external edit of `config.json`, **Reload** in the GUI and do not Save
first, or the stale in-memory list can overwrite disk. The listener reloads config
per request from disk; the SwiftUI GUI holds config in memory and only refreshes on
launch or Reload.

## Ping setup

Ping Uptime Monitor 3.0.0 (`neat.software.Ping`) has a single webhook slot. In
Ping, paste:

- **URL:** `http://127.0.0.1:8789/ping`
- **Method:** `POST`

> **Do not use `?wait=true` on the Ping URL.** That query is a test-only hook that
> makes the listener wait for all deliveries before responding. Ping's real webhook
> stays a plain `POST /ping`.

Live Ping payloads are `application/x-www-form-urlencoded` with a lowercase
`message` field only (not `MESSAGE`, `NAME`, `URL`, or `STATUS`). Lookup is
case-sensitive, so a destination that maps `{ "var": "MESSAGE" }` will send an
empty body. Ping fires webhooks only on down/alerting, not on recovery. Grok Bot
cannot write Ping's settings because TCC blocks the container; paste the URL in
Ping's UI.

The current Ping route has two enabled destinations:

1. **Pushover** — fields mode, `message` mapped from lowercase `message`,
   `token`/`user` from Keychain aliases, `POST https://api.pushover.net/1/messages.json`.
2. **Grok Bot** — passthrough, `POST http://127.0.0.1:8793/alert`, no headers, no
   field map. This is the renamed former "Local wake". The old disabled
   `api.x.ai` "Grok Bot" destination was removed and must not be revived as the
   intended setup.

A companion local inbox receives that second fan-out: native Swift binary (not
Python) at `~/harness-tasks/bin/webhookmux-alert-inbox`, source
`~/harness-tasks/src/webhookmux-alert-inbox/main.swift`, launchd
`local.vds.WebhookMux.alertinbox`. `GET http://127.0.0.1:8793/health` and
`POST /alert` writes JSON `{receivedAt, contentType, body}` under
`~/Library/Application Support/WebhookMux/alerts/inbox`.
`~/harness-tasks/bin/wait-for-alert` drains the inbox to processed and exits so a
background shell can wake Grok Bot with no model use while idle. Do not put a
Cursor routine webhook secret or `grok-bearer` on the Mac.

Cutover was verified with a real Ping down: delivery `9E93B5A3` at
2026-11-30 18:10:08 Asia/Shanghai, inbox 202 + Pushover 200, after fixing the
`MESSAGE` vs `message` case bug. A later live down for `vm1.stinebaker.net`
(`83D85818` at 18:43:13 Asia/Shanghai) also delivered (Grok Bot 202, Pushover 200).

Add more routes (e.g. `/uptime-kuma`, `/script`) without changing code.

## Config (`~/Library/Application Support/WebhookMux/config.json`)

Written atomically (temp file + rename) by the app; invalid config is rejected and
never written. Secrets are **never** stored here — only aliases.

```json
{
  "listen": { "host": "127.0.0.1", "port": 8789, "allowGET": false },
  "routes": [
    {
      "name": "Ping",
      "path": "/ping",
      "methods": ["POST"],
      "destinations": [
        {
          "name": "Pushover",
          "enabled": true,
          "url": "https://api.pushover.net/1/messages.json",
          "method": "POST",
          "contentType": "application/x-www-form-urlencoded",
          "body": { "mode": "fields", "fields": {
            "token":   { "secret": "pushover-token" },
            "user":    { "secret": "pushover-user" },
            "message": { "var": "message" }
          } },
          "headers": {},
          "retries": 2
        },
        {
          "name": "Grok Bot",
          "enabled": true,
          "url": "http://127.0.0.1:8793/alert",
          "method": "POST",
          "contentType": "application/x-www-form-urlencoded",
          "body": { "mode": "passthrough", "fields": {} },
          "headers": {},
          "retries": 2
        }
      ]
    }
  ]
}
```

Value kinds: `{ "literal": "text" }`, `{ "var": "message" }` (incoming body key,
case-sensitive), or `{ "secret": "alias" }` (Keychain). Body modes: `passthrough`
(raw bytes + original content type), `fields` (form-urlencoded), `json` (built with
`JSONSerialization`, so quotes/newlines are escaped correctly — never interpolate
raw strings into JSON).

## Secrets and Keychain

Service `local.vds.WebhookMux`, account = alias. Use the Secrets pane to
Set/Replace/Delete values; they are masked after entry and never written to config,
logs, or git. The live Ping route uses aliases such as `pushover-token` and
`pushover-user`. Never put live Pushover, Grok, or Cursor secrets in docs, samples,
logs, chat, or git. No live secrets are used by this repository's tests —
verification uses local sinks.

## Verifying locally

The launchd listener must be running. POST a Ping-shaped form body and inspect the
redacted log. Use lowercase `message` to match the live mapping:

```bash
curl -sS -X POST 'http://127.0.0.1:8789/ping' \
  -d 'message=Disk%20low'
curl -sS -X POST 'http://127.0.0.1:8789/ping?wait=true' \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  -d 'message=Disk%20low'
```

The `?wait=true` form is for local tests only (including Send Test Event in the
GUI). For integration tests, destinations point at local HTTP sinks so no real
credentials or network services are involved.

## Progress

See `PLAN.md` for the phase status, resume table, and progress log.
