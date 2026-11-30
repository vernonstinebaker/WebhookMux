# AGENTS.md — WebhookMux

User-facing project guidance for agents and humans working in this repository.

## Purpose and repo

WebhookMux is a small, Swift-only macOS SwiftUI app that fans one inbound HTTP
request out to multiple named destinations, with secrets held in the Keychain.
The **always-on model is a user-domain launchd listener**, not a menu bar app.
The SwiftUI GUI does not listen; it is for configuration only. Send Test Event
fails with connection refused if only the GUI is open. Primary use case is Ping
Uptime Monitor, but there is no Ping-specific code path.

- Repo: `git@orangepi:vds/WebhookMux.git` (private, owner `vds`, Gitea on orangepi).
- Work tree: `~/Programming/Swift/WebhookMux` (EnvoyUltra), verified readable and
  writable. `~/work/WebhookMux` is a leftover copy and is not used. Fleet
  conventions come from `~/Programming/Swift/AGENTS.md` (read-only reference); this
  file takes precedence.
- Identifier family (one family, no exceptions): bundle id and Keychain service
  `local.vds.WebhookMux`; launchd label `local.vds.WebhookMux.listener`.
- App Sandbox is **off**, like other personal fleet apps. `CODE_SIGNING_ALLOWED` is
  `NO` in the Xcode project; Release installs are signed after the fact (see
  Signing below). No sudo, no root-owned files, no system-domain daemons, no
  passwordless sudo.

## Project file and tools

- `WebhookMux.xcodeproj` uses the **Xcode 27 JSON format**: `project.xcproj` is the
  source of truth (`project.pbxproj` must never coexist). Edit the JSON directly,
  then canonicalize with `xcrun xcprojformatter --update WebhookMux.xcodeproj`.
- Shared scheme lives in `xcshareddata/xcschemes/`; never commit `xcuserdata/`.
- Swift-only, latest Swift toolchain (Swift 6 language mode, strict concurrency).
  Swift Testing (`@Test`, `#expect`, `#require`) instead of XCTest. **No Python**
  anywhere (icon generator is Swift; build phase is shell + PlistBuddy).
- XcodeGen is retired; do not reintroduce `project.yml` or generated pbxproj files.

## Versioning (fleet rule)

Every build is stamped from git in an **`Inject Git Version`** build phase:

- `CFBundleShortVersionString` = HEAD commit date as `YYYY.M.D` (no leading zeros).
- `CFBundleVersion` = `YYYYMMDDNN` (date + count of commits on that date up to HEAD).
- `GitCommit` (custom key) = short hash.
- About pane shows `YYYY.M.D (YYYYMMDDNN, shortsha)` read from `Bundle.main`.
  **No hardcoded versions in source or UI.**

The phase writes to the *built* Info.plist **only when a value changed**, declares it
as `input-paths` and a stamp file as `output-paths`, and is `run-on-every-build`.
An unconditional PlistBuddy `Set` invalidates the incremental CodeSign seal; launchd
then refuses to spawn the app with RBS errno 163 while `codesign -dv` looks healthy.
Without git, fall back to UTC date + `01`.

## Signing (Release installs)

- Identity: `Apple Development: Vernon STINEBAKER (5UA94R9MZH)`, team `KM3W5N4WXF`.
- Hardened runtime, identifier `local.vds.WebhookMux`.
- Copy the app with `ditto`, never `cp -R`.
- Verify with `codesign --verify --deep --strict`.
- Existing recipe: `~/harness-tasks/c100-webhook-mux-reinstall.sh` (DerivedData
  `~/work/WebhookMux-release-build`, stage `~/work/WebhookMux-release-stage`).
- After replacing `/Applications/WebhookMux.app`, kickstart the listener:
  `launchctl kickstart -k gui/$(id -u)/local.vds.WebhookMux.listener`. Do not
  leave the listener down. Do not boot out, unload, or uninstall the mux
  listener or the alert-inbox login item unless the user explicitly asks.

## Security rules

- **Secrets live only in the Keychain** under service `local.vds.WebhookMux`, keyed
  by alias (for example `pushover-token`, `pushover-user`). Config holds aliases,
  never values. Never print, log, or commit a secret; mask values in the UI. Never
  put live Pushover, Grok, or Cursor secrets in docs, samples, logs, chat, or git.
- Do not put a Cursor routine webhook secret or `grok-bearer` on the Mac. The
  intended Grok Bot destination is a local passthrough to
  `http://127.0.0.1:8793/alert`, not `api.x.ai`. The old disabled `api.x.ai`
  "Grok Bot" destination was removed and must not be revived in samples or docs
  as the intended setup.
- Delivery log is a capped, redacted JSONL ring (last 200) at
  `~/Library/Application Support/WebhookMux/deliveries.jsonl`. No URLs with
  secrets, no headers, no bodies, no token values.
- Listener binds `127.0.0.1` by default; non-loopback bind is an explicit opt-in.
- `?wait=true` is a **test-only** query that waits for fan-out. The real Ping
  webhook URL is `http://127.0.0.1:8789/ping` (POST) and must never include
  `?wait=true`.
- Field-name lookup is case-sensitive: `resolveValue` does `variables[name]`
  and missing vars become empty (Pushover returns HTTP 400 if `message` is empty).
- `Destination.id` is the destination name; two destinations cannot share a name.

## Architecture map

- `WebhookMux/WebhookMuxApp.swift` — `@main`: `--listen` runs the headless listener,
  else SwiftUI.
- `WebhookMux/Core/` — config models, atomic persistence, templates, aliases,
  redacted delivery log, fan-out and retries. Body modes: `passthrough` (raw
  incoming body + `contentType`; 0 fields / 0 headers is correct and still
  delivers the full message), `fields`, and `json`.
- `WebhookMux/Listener/` — `NWListener` HTTP server, route matching, parsing.
- `WebhookMux/Agent/` — launchd plist template + `launchctl` wrappers.
- `WebhookMux/UI/` — SwiftUI views and `@Observable MuxStore`. The destination
  row leading icon toggles Enabled (`onIconTap`); the DestinationEditor Enabled
  switch still works. Send Test Event posts a Ping-shaped form body
  (`message=Test%20event`) to the launchd listener with `?wait=true`.
- Config: `~/Library/Application Support/WebhookMux/config.json` (see README
  §Config). The listener reloads config from disk on each request. The SwiftUI
  GUI holds config in memory and only refreshes on launch or Reload. After an
  external edit of `config.json`, Reload in the GUI and do not Save first, or
  the stale in-memory list can overwrite disk. A file watcher was offered and
  not built; a Routes→Services rename was offered and not approved; an optional
  menu bar extra was deferred and must not replace launchd. Do not implement
  these unless they are already present.
- Always-on listener: user-domain launchd, label `local.vds.WebhookMux.listener`,
  plist `~/Library/LaunchAgents/local.vds.WebhookMux.listener.plist`, program
  `/Applications/WebhookMux.app/Contents/MacOS/WebhookMux --listen --config "/Users/user/Library/Application Support/WebhookMux/config.json"`,
  `RunAtLoad` and `KeepAlive` true. Default listen `127.0.0.1:8789`, route
  `POST /ping`.
- Companion local inbox: native Swift binary (not Python) at
  `~/harness-tasks/bin/webhookmux-alert-inbox`, source
  `~/harness-tasks/src/webhookmux-alert-inbox/main.swift`, launchd
  `local.vds.WebhookMux.alertinbox`. `GET http://127.0.0.1:8793/health`,
  `POST /alert` writes JSON `{receivedAt, contentType, body}` under
  `~/Library/Application Support/WebhookMux/alerts/inbox`.
  `~/harness-tasks/bin/wait-for-alert` drains inbox to processed and exits so a
  background machine Shell (`block_until_ms 0`) can wake Grok Bot with no model
  use while idle.
- Ping Uptime Monitor 3.0.0 (`neat.software.Ping`) has a single webhook slot.
  Live payload is `application/x-www-form-urlencoded` with a lowercase
  `message` field only (not `MESSAGE`/`NAME`/`URL`/`STATUS`). Ping fires
  webhooks only on down/alerting, not recovery. Grok Bot cannot write Ping's
  settings because TCC blocks the container; the user pastes the URL in Ping's
  UI. Current Ping route destinations: (1) Pushover — enabled, fields mode,
  `message` mapped from lowercase `message`, token/user from Keychain aliases,
  `POST https://api.pushover.net/1/messages.json`; (2) Grok Bot — enabled,
  passthrough, `POST http://127.0.0.1:8793/alert`, no headers, no field map
  (renamed former "Local wake").

## Common commands

```bash
xcrun xcprojformatter --update WebhookMux.xcodeproj
swift Scripts/make_icon.swift
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' build
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' -only-testing:WebhookMuxTests test
```

Update `PLAN.md` (Resume table, Progress Log) when finishing a phase or an
operational docs/fix follow-up, and make a focused git commit. Do not commit
secrets, `xcuserdata/`, or build products.
