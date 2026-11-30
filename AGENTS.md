# AGENTS.md — WebhookMux

User-facing project guidance for agents and humans working in this repository.

## Purpose and repo

WebhookMux is a small, Swift-only macOS SwiftUI app that runs a **local webhook
listener** and fans one inbound HTTP request out to multiple named destinations, with
secrets held in the Keychain and a user-domain launchd agent. Primary use case is Ping
Uptime Monitor, but there is no Ping-specific code path.

- Repo: `git@orangepi:vds/WebhookMux.git` (private, owner `vds`, Gitea on orangepi).
- Work tree for this run: `~/Programming/Swift/WebhookMux` (EnvoyUltra), verified
  readable and writable. `~/work/WebhookMux` is a leftover copy and is not used. Fleet
  conventions come from `~/Programming/Swift/AGENTS.md` (read-only reference); this
  file takes precedence.
- Identifier family (one family, no exceptions): bundle id and Keychain service
  `local.vds.WebhookMux`; launchd label `local.vds.WebhookMux.listener`.
- App Sandbox is **off**, like other personal fleet apps. No sudo, no root-owned
  files, no system-domain daemons, no passwordless sudo.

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

## Security rules

- **Secrets live only in the Keychain** under service `local.vds.WebhookMux`, keyed
  by alias (`pushover-token`, `pushover-user`, `grok-bearer`). Config holds aliases,
  never values. Never print, log, or commit a secret; mask values in the UI.
- Delivery log is a capped, redacted JSONL ring (last 200). No URLs with secrets,
  no headers, no bodies, no token values.
- Listener binds `127.0.0.1` by default; non-loopback bind is an explicit opt-in.
- `?wait=true` is a **test-only** query that waits for fan-out. Real Ping webhook
  must be a plain `POST /ping` and is not changed by this work.
- Do not request or use live Pushover/Grok secrets; verify with local test sinks.
- No launchd agent is installed into the live login session by this implementation
  run; the plist is a template the app can install later.

## Architecture map

- `WebhookMux/WebhookMuxApp.swift` — `@main`: `--listen` runs the headless listener,
  else SwiftUI.
- `WebhookMux/Core/` — config models, atomic persistence, templates, aliases,
  redacted delivery log, fan-out and retries.
- `WebhookMux/Listener/` — `NWListener` HTTP server, route matching, parsing.
- `WebhookMux/Agent/` — launchd plist template + `launchctl` wrappers.
- `WebhookMux/UI/` — SwiftUI views and `@Observable MuxStore`.
- Config: `~/Library/Application Support/WebhookMux/config.json` (see README §Config).
- Ping expectations: `POST /ping` with `$MESSAGE`, `$NAME`, `$URL`, `$STATUS`;
  trigger “Alerting and back up”; destinations Pushover + Grok Bot (Grok disabled
  until its secret alias is set).

## Common commands

```bash
xcrun xcprojformatter --update WebhookMux.xcodeproj
swift Scripts/make_icon.swift
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' build
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' -only-testing:WebhookMuxTests test
```

Update `PLAN.md` (Resume table, phase checkboxes, Progress Log) at the end of every
phase and make a focused git commit. Do not commit secrets, `xcuserdata/`, or build
products.
