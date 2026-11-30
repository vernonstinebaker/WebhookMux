# WebhookMux

A small macOS app that listens locally for one webhook and fans it out to several
destinations. Built for Ping Uptime Monitor's single webhook slot, but generic: named
routes, per-route destinations, Keychain-backed secrets, and a user-domain launchd
agent. No hosted service, no accounts, no sudo.

Repo: `git@orangepi:vds/WebhookMux.git` (private).

## What it does

- Listener binds `127.0.0.1:8789` by default (configurable; non-loopback is opt-in).
- `POST /ping` (optionally `GET` per route) accepts form-urlencoded or JSON bodies.
- Responds `202 Accepted` with a delivery ID immediately, then fans out concurrently.
- Destinations support literal values, `$VAR` substitutions from the incoming body,
  and `{{secret:alias}}` Keychain lookups; `passthrough`, `fields`, or `json` bodies.
- Bounded retries (2 by default) on transport errors, 429 and 5xx, with backoff.
- Capped, redacted JSONL delivery log (last 200 attempts). Secrets never appear in
  config, logs, stdout/stderr, or git.
- SwiftUI management app with Routes / Secrets / Agent / About panes.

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

1. Build or archive the app and place it in `/Applications` (or run from DerivedData).
2. Launch WebhookMux. Configure routes and secrets in the UI.
3. The Agent pane generates a launchd plist template and can dry-run it to a temporary
   directory. The implementation run did **not** install a permanent agent, bootstrap
   launchd, or change any Ping webhook. The install/start/stop paths are implemented for
   the user to invoke later; everything stays inside the user's home and uses no sudo.
4. Headless mode (used by the agent):

   ```bash
   /Applications/WebhookMux.app/Contents/MacOS/WebhookMux --listen \
     --config "$HOME/Library/Application Support/WebhookMux/config.json"
   # Optional for isolated local verification:
   #   --log /tmp/wm-e2e/deliveries.jsonl
   ```

The app is deliberately **not sandboxed**, so it can bind loopback and access the
Keychain like other personal fleet apps.

## Ping setup

In Ping (Neat Software), open the monitor's webhook/notification setting and set:

- **URL:** `http://127.0.0.1:8789/ping`
- **Method:** `POST`
- **Trigger:** **“Alerting and back up”** (status change/outage/backup). Do **not**
  choose “every response” — it would flood the log and Pushover.

> **Do not use `?wait=true` on the Ping URL.** That query is a test-only hook that
> makes the listener wait for all deliveries before responding. Ping's real webhook
> stays a plain `POST /ping`. This repository's implementation did not change any
> live Ping webhook; cutting over is gated on the user.

Ping substitutes `$MESSAGE`, `$NAME`, `$URL`, and `$STATUS` into the request. The
sample "Ping" route maps them to Pushover (`message`, `title`, `url`) and to a Grok
Bot JSON body (`message`, `monitor`, `url`, `status`). The Grok Bot destination ships
**disabled** and stays disabled until the `grok-bearer` secret is set; enabling it
without a secret produces no delivery.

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
            "message": { "var": "MESSAGE" },
            "title":   { "var": "NAME" },
            "url":     { "var": "URL" }
          } },
          "headers": { "X-WebhookMux-Route": { "literal": "ping" } },
          "retries": 2
        },
        {
          "name": "Grok Bot",
          "enabled": false,
          "url": "https://api.x.ai/v1/routines/webhook",
          "method": "POST",
          "contentType": "application/json",
          "body": { "mode": "json", "fields": {
            "message": { "var": "MESSAGE" },
            "monitor": { "var": "NAME" },
            "url":     { "var": "URL" },
            "status":  { "var": "STATUS" }
          } },
          "headers": { "Authorization": { "secret": "grok-bearer" } },
          "retries": 2
        }
      ]
    }
  ]
}
```

Value kinds: `{ "literal": "text" }`, `{ "var": "NAME" }` (incoming body key), or
`{ "secret": "alias" }` (Keychain). Body modes: `passthrough` (raw bytes + original
method/content type), `fields` (form-urlencoded), `json` (built with
`JSONSerialization`, so quotes/newlines are escaped correctly — never interpolate
raw strings into JSON).

## Secrets and Keychain

Service `local.vds.WebhookMux`, account = alias. Use the Secrets pane to
Set/Replace/Delete values; they are masked after entry and never written to config,
logs, or git. Defined aliases: `pushover-token`, `pushover-user`, `grok-bearer`.
No live secrets are used by this repository's tests — verification uses local sinks.

## Verifying locally

With the listener running, POST a form body and inspect the redacted log:

```bash
curl -sS -X POST 'http://127.0.0.1:8789/ping' \
  -d 'MESSAGE=Disk%20low&NAME=Mac%20mini&URL=https%3A%2F%2Fexample.invalid&STATUS=down'
curl -sS -X POST 'http://127.0.0.1:8789/ping?wait=true' -H 'Content-Type: application/json' \
  -d '{"MESSAGE":"Disk low","NAME":"Mac mini","URL":"https://example.invalid","STATUS":"down"}'
```

The `?wait=true` form is for local tests only. For integration tests, destinations
point at local HTTP sinks so no real credentials or network services are involved.

## Progress

See `PLAN.md` for the phase status, resume table, and progress log.
