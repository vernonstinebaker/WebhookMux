# WebhookMux — Implementation Plan

> **Location note (2026-11-30, updated at start of Phase 1):** EnvoyUltra access was
> re-verified (`READ_OK` and `WRITE_OK`) and **all work now happens in
> `/Users/user/Programming/Swift/WebhookMux`**. `~/work/WebhookMux` is a leftover copy
> and is not used. Project conventions from `~/Programming/Swift/AGENTS.md` remain a
> read-only reference.

**Review notes (approved 2026-11-30; binding for the Phase 0–6 implementation run).**
Those phases proved the listener with `curl` and local test sinks only. The
constraints below are historical: no live Ping cutover, no permanent launchd
install, and a sample Grok Bot destination left disabled pending secrets.

1. Identifiers are one family: bundle id and Keychain service
   `local.vds.WebhookMux`, launchd label `local.vds.WebhookMux.listener`.
2. App Sandbox stays **off**, like other personal fleet apps.
3. The original sample Ping route included a **Grok Bot destination, disabled**,
   pointing at `api.x.ai`. That destination was later removed and must not be
   revived as the intended setup.
4. Ping must **not** use `?wait=true` — that query is for tests only. A real Ping
   alert uses plain `POST /ping`; waiting for fan-out would hold Ping's request open.
5. The implementation run itself did not change Ping's webhook, install a
   permanent launchd agent, or use live secrets.
6. After each phase, update this PLAN.md (Resume table, checkboxes, Progress Log) and
   make a focused git commit.

**Current operations (as of 2026-11-30 evening Asia/Shanghai):**

- The always-on model is a permanent user-domain launchd listener
  (`local.vds.WebhookMux.listener`, `RunAtLoad` + `KeepAlive`). The SwiftUI GUI
  does not listen.
- Ping cutover is in place. Live webhook URL: `http://127.0.0.1:8789/ping` (POST),
  never with `?wait=true`. Ping 3.0.0 sends `application/x-www-form-urlencoded`
  with a lowercase `message` field only, and only on down/alerting (not recovery).
- Sample and intended destinations: Pushover (enabled, fields, `{ "var": "message" }`,
  token/user Keychain aliases) and Grok Bot (enabled, JSON body with
  `message`, `POST` to the Cursor "Ping down wake" routine webhook,
  `Authorization` from the `grok-bearer` Keychain alias). Never put the live
  webhook key in docs, samples, logs, chat, or git.
- Release installs are signed after the fact (see README). Copy with `ditto`.
- After an external `config.json` edit, Reload in the GUI and do not Save first.
  Do not implement the offered-and-declined file watcher, Routes→Services rename,
  or a menu bar extra that replaces launchd.
- Secrets stay in Keychain service `local.vds.WebhookMux`. Never put live secrets
  in docs, samples, logs, chat, or git.

**Name:** `WebhookMux` (PascalCase; repo `WebhookMux`, bundle id/Keychain service
`local.vds.WebhookMux`, launchd label `local.vds.WebhookMux.listener`). “Mux” describes
one inbound webhook fanned out to many destinations; it is deliberately distinct from
the Go tool `hookmux`.

**This file is the single source of truth for planning and progress.**

---

## Resume here — read this first

Update this table **before starting a phase** and **again when finishing it**.

| Field | Value |
|-------|-------|
| Status | `done` |
| Active phase | None — Phases 0–6 complete; Ping cutover and launchd listener are in place |
| Active task | None |
| Last completed task | Docs updated to current operations; Send Test Event posts lowercase `message` |
| WIP notes | Working tree is `/Users/user/Programming/Swift/WebhookMux` (EnvoyUltra). `~/work/WebhookMux` is a leftover copy and is not used. Always-on launchd listener is installed; do not unload it. The alert-inbox login item and `wait-for-alert` were removed after the webhook wake cutover. Secrets stay in Keychain. |
| Last verification | Real Ping downs on 2026-11-30 (Asia/Shanghai): delivery `9E93B5A3` at 18:10:08 (inbox 202 + Pushover 200) after the `MESSAGE` vs `message` case fix; delivery `83D85818` for `vm1.stinebaker.net` at 18:43:13 (Grok Bot 202, Pushover 200). |
| Blockers | None at present. User performs all sudo; app requires none. Do not put live secrets in docs, git, or chat. |

**Status values:** `not_started` · `in_progress` · `blocked` · `phase_complete` · `done`

---

## 1. Goal

A small, reusable, **Swift-only macOS app** that manages a local webhook listener and
fans one incoming HTTP request out to multiple destinations.

Primary first use: **Ping Uptime Monitor** (Neat Software, bundle id
`neat.software.Ping`) has a single webhook slot. Ping POSTs once to
`http://127.0.0.1:8789/ping`; the listener forwards the same event to **Pushover**
and a **Grok Bot routine webhook** (JSON POST with `Authorization` from a Keychain alias), with room
for more URLs later. The design is generic: named routes, per-route destinations,
no Ping-specific code paths.

Why build it: the existing fan-out tools are real but wrong-shaped for a personal Mac
utility (see §3). We want a native SwiftUI settings window, Keychain-backed secrets,
and a user-domain launchd agent — nothing hosted, nothing multi-tenant.

---

## 2. Scope / out of scope

**In scope**

- macOS SwiftUI management app (single window, sidebar).
- Local HTTP listener as a **user-domain launchd agent**; no sudo, no passwordless sudo.
- Multiple **named routes** (listen paths), each with its own enabled/disabled
  destination list; not a single global fan-out.
- Incoming `POST` (optionally `GET` per route) with
  `application/x-www-form-urlencoded` and JSON bodies.
- Per-destination method/content-type/body overrides, body templates, extra headers.
- Header names and template structure in a local config file; **secret values only in
  the Keychain** (referenced by alias).
- Incoming body variables are looked up case-sensitively. Live Ping 3.0.0 sends
  a lowercase `message` field only (not `MESSAGE`/`NAME`/`URL`/`STATUS`).
- Retries (bounded, with backoff), enable/disable per destination, short capped
  delivery log.
- Fleet versioning (`Inject Git Version`), proper generated app icon, Swift Testing
  unit/integration tests, private Gitea repo documented for later creation.

**Out of scope**

- No hosted cloud service, no accounts/login, no multi-tenant gateway, no billing.
- No web-based admin console, no remote management, no database.
- No arbitrary user-authored JavaScript/templating language; only the small `$VAR` /
  `{{secret:alias}}` syntax below.
- No native Ping integration; Ping just speaks HTTP to us.
- No sudo, no system-domain launchd daemon, no root-owned files.
- No Python anywhere (icon generator is Swift; build phase is shell + `PlistBuddy`).

---

## 3. Why not reuse (brief)

- **WebhookX** (`webhookx-io/webhookx`) — capable webhook gateway with Admin API and
  brew formula, but a service to operate, far heavier than a personal Mac app.
- **hookmux** (`greboid/hookmux`) — Go + YAML multiplexer; no SwiftUI, no Keychain,
  no native agent management.
- **hikyaku** — YAML relay with an AI router; much more surface than needed.
- **WebhookHQ / hooksnode** — hosted/self-hosted inspector and delivery products.

Reuse none; build the small native app described here.

---

## 4. Architecture

### 4.1 Targets and process model

Keep it small: **one Xcode target** (`WebhookMux`, macOS app) with a headless listener
mode, plus one test target.

- `WebhookMux/WebhookMuxApp.swift` — custom `@main`: if arguments contain `--listen`,
  run the headless listener and exit; otherwise construct the SwiftUI `App`. No
  `NSApplication` setup on the listener path.
- Launchd runs the *same* executable:
  `<app>/Contents/MacOS/WebhookMux --listen --config <Application Support config path>`.
  One binary, one Info.plist, one version stamp — no helper target to keep in sync.
- Shared Swift modules inside the target (folders under `WebhookMux/`, not packages):
  `Core/` (config models, templates, Keychain aliases, delivery log, fan-out),
  `Listener/` (HTTP server, route matching), `Agent/` (launchd plist + `launchctl`),
  `UI/` (SwiftUI views and `MuxStore`).

Stack: latest Swift toolchain (Swift 6 language mode, strict concurrency), Foundation
`URLSession` for outbound requests, Apple `Network.framework` (`NWListener`) or
`Network.framework`-backed minimal HTTP parsing for the inbound listener — choose
`NWListener` to avoid third-party dependencies. No SwiftNIO, no Vapor. If HTTP parsing
by hand proves fragile, a single small Swift package dependency is acceptable, but
prefer standard-library-only first.

### 4.2 Configuration (no secrets on disk)

Local JSON file at `~/Library/Application Support/WebhookMux/config.json`, written
atomically (temp file + rename) by the app.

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
          "url": "https://api2.cursor.sh/automations/webhook/YOUR-WEBHOOK-ID",
          "method": "POST",
          "contentType": "application/json",
          "body": { "mode": "json", "fields": { "message": { "var": "message" } } },
          "headers": { "Authorization": { "secret": "grok-bearer" } },
          "retries": 2
        }
      ]
    }
  ]
}
```

The intended Grok Bot destination is an enabled **JSON** POST to the Cursor
"Ping down wake" routine webhook, with Ping's lowercase `message` and
`Authorization` from the `grok-bearer` Keychain alias. The old disabled
`api.x.ai` destination was removed and must not be revived. The local inbox
path was removed. Never put the live routine webhook key in docs, samples,
logs, chat, or git.

- Values in `fields`/`headers` are one of: `{ "literal": "..." }`,
  `{ "var": "message" }` (from the incoming form/JSON keys; lookup is
  case-sensitive and missing vars become empty), or `{ "secret": "alias" }`
  (Keychain lookup at send time). `Destination.id` is the destination name;
  two destinations cannot share a name.
- `body.mode`: `passthrough` (forward raw inbound bytes + content-type),
  `fields` (form-urlencoded), or `json` (build a JSON object with `JSONSerialization`
  so `$VAR` values are correctly escaped — **never** raw string interpolation into
  JSON).
- Keychain service `local.vds.WebhookMux`, account = alias. The live Ping route
  uses aliases such as `pushover-token` and `pushover-user`. The app has an alias
  manager pane (add/replace/delete) that never displays a saved value again.

### 4.3 Listener behaviour

- Bind `127.0.0.1:8789` by default (configurable); refuse non-loopback binding unless
  the user explicitly edits the host (document Tailscale use as opt-in).
- Route match by exact path (`/ping`); unknown path → 404. Method not allowed → 405.
- Parse body by content type: form-urlencoded → key/values; JSON → flat top-level
  keys; preserve raw bytes for passthrough.
- On receipt: respond **202 Accepted with a delivery ID** immediately, then fan out
  concurrently in a `TaskGroup`. For tests/verification only, `?wait=true` makes the
  listener wait for all destinations and return a JSON summary. **Ping must never use
  `?wait=true`** (see §6); the real Ping webhook is a plain `POST /ping`.
- Each destination: honour `enabled`, build request (template resolution + Keychain
  lookup), send with `URLSession`, retry 2 times by default on transport error, 429
  or 5xx with 0.25s/1s backoff; do not retry other 4xx. Cap total time per attempt.
- The listener re-reads config from disk on each request, so UI edits that have
  been saved apply without a restart. The SwiftUI GUI holds config in memory and
  only refreshes on launch or Reload. After an external edit of `config.json`,
  Reload in the GUI and do not Save first, or the stale in-memory list can
  overwrite disk. A file watcher was offered and not built. App writes are
  atomic; invalid config is rejected by the UI and never written.
- Append one redacted entry per attempt to a capped JSONL ring (last 200) in
  Application Support: timestamp, route, destination, HTTP status, duration, attempts,
  error class. **No URLs with secrets, no headers, no bodies in logs.**

### 4.4 Launchd agent

- Template plist resource in the app: `Resources/launchd/local.vds.WebhookMux.listener.plist`
  (label `local.vds.WebhookMux.listener`, `ProgramArguments` as in §4.1, `RunAtLoad`,
  `KeepAlive`, stdout/stderr to a redacted log file in Application Support).
- App can Install (write `~/Library/LaunchAgents/local.vds.WebhookMux.listener.plist`, no
  sudo), Start (`launchctl bootstrap gui/$UID <plist>`), Stop
  (`launchctl bootout gui/$UID/<label>`), Restart (`kickstart -k`), and show status
  (`launchctl print gui/$UID/<label>` → pid / last exit status).
- The app never writes outside the user's home and never escalates privileges.
- **App Sandbox is OFF** (`ENABLE_APP_SANDBOX = NO`), like other personal fleet apps;
  the listener binds loopback and Keychain access is via the app's own service.
- The app still ships a plist template and Agent-pane dry-run/status controls.
  Operationally, the always-on model is a **permanent** user-domain launchd
  listener already installed at
  `~/Library/LaunchAgents/local.vds.WebhookMux.listener.plist`, with
  `RunAtLoad` and `KeepAlive` true, running
  `/Applications/WebhookMux.app/Contents/MacOS/WebhookMux --listen --config "/Users/user/Library/Application Support/WebhookMux/config.json"`.
  The SwiftUI GUI does not listen; Send Test Event fails with connection refused
  if only the GUI is open. An optional menu bar extra was deferred and must not
  replace launchd. Do not boot out, unload, or uninstall the mux listener unless the user asks. The alert-inbox login item was removed and must not be reinstalled.

---

## 5. UI

`NavigationSplitView` macOS window, four sections:

1. **Routes** — list of named routes with path + enabled destination count. Editor:
   name, listen path, allowed methods, "allow GET" toggle, and a destination table
   (name, enabled, URL, method, content type, retries) with add/remove/reorder.
   Detail sheet for body mode and fields/headers (literal / `$VAR` / secret alias).
   The destination row leading icon toggles Enabled (`onIconTap`); the
   DestinationEditor Enabled switch still works. After an external config edit,
   use Reload and do not Save first. A “Send test event” button posts a
   Ping-shaped form body (`message=Test%20event`) to the launchd listener with
   `?wait=true` (test only). That post fails with connection refused if only the
   GUI is open.
2. **Secrets** — alias list with “Set/Replace/Delete”; values are written straight to
   the Keychain, masked in the UI, never in config or logs.
3. **Agent** — host/port, install/start/stop/restart controls, live status, log file
   location, tail of the delivery log with filter by route/destination.
4. **About** — app name, one-line description, and all three version values from
   `Bundle.main` (see §7), formatted `2026.11.30 (2026113001, a1b2c3d)`.

`MuxStore`: a single `@Observable`, `@MainActor` model owning config load/save,
Keychain aliases, agent control, and the delivery log. `SWIFT_DEFAULT_ACTOR_ISOLATION
= MainActor` project-wide; listener-side network work lives in `nonisolated` types.

---

## 6. Ping setup (document in README)

Ping Uptime Monitor 3.0.0 (`neat.software.Ping`) has a single webhook slot. In
Ping's UI, paste:

- URL: `http://127.0.0.1:8789/ping`
- Method: `POST`

**Never append `?wait=true` to the Ping URL.** That query is a test-only hook that
blocks the response until all deliveries finish. Grok Bot cannot write Ping's
settings because TCC blocks the container; the user pastes the URL in Ping's UI.

Live payloads are `application/x-www-form-urlencoded` with a lowercase `message`
field only (not `MESSAGE`/`NAME`/`URL`/`STATUS`). `resolveValue` is case-sensitive,
so a `{ "var": "MESSAGE" }` mapping yields an empty Pushover body (HTTP 400).
Ping fires webhooks only on down/alerting, not on recovery.

Current Ping route destinations (secret values stay in Keychain, never in docs):

1. **Pushover** — enabled, fields mode, `message` mapped from lowercase `message`,
   token/user from Keychain aliases, `POST https://api.pushover.net/1/messages.json`.
2. **Grok Bot** — enabled, JSON body with `message`, `POST` to the Cursor
   "Ping down wake" routine webhook, `Authorization` from the `grok-bearer`
   Keychain alias. The old disabled `api.x.ai` destination was removed and
   must not be revived. The local inbox and `wait-for-alert` were removed.

Cutover was verified with a real Ping down: delivery `9E93B5A3` at 2026-11-30
18:10:08 Asia/Shanghai, inbox 202 + Pushover 200, after fixing the `MESSAGE` vs
`message` case bug. A later live down for `vm1.stinebaker.net` (`83D85818` at
18:43:13 Asia/Shanghai) also delivered (Grok Bot 202, Pushover 200).

The route name/path can be reused for other monitors; add routes like
`/uptime-kuma`, `/script` without changing code.

---

## 7. Xcode project, versioning, icon

**Project format:** `WebhookMux.xcodeproj` uses the **Xcode 27 JSON format**
(`project.xcproj`, not `project.pbxproj`). `project.xcproj` is the source of truth:
edit JSON directly, then run `xcprojformatter --update WebhookMux.xcodeproj`. Prefer
the `xcodeproj` CLI for settings/targets. XcodeGen is retired fleet-wide. Shared scheme
in `xcshareddata/xcschemes/WebhookMux.xcscheme`; never commit `xcuserdata/`.

**Versioning (mandatory):** add an `Inject Git Version` build phase that writes the
built Info.plist **only when a value changed**:

- `CFBundleShortVersionString` = HEAD commit date as `YYYY.M.D`, no leading zeros
  (`2026.11.30`, `2026.1.5`).
- `CFBundleVersion` = `YYYYMMDDNN`: zero-padded date + two-digit count of commits on
  that date up to and including HEAD (`2026113001`).
- `GitCommit` (custom key) = short hash.

Shell phase (no Python) using `git`, `date`, `/usr/libexec/PlistBuddy`; target
`${INFOPLIST_PATH}` (macOS → `.../Contents/Info.plist`). Declare the built Info.plist
as `input-paths` and a stamp file as `output-paths`, otherwise Xcode may schedule the
phase before `ProcessInfoPlistFile` and the seeds win. **Write only on change**: an
unconditional PlistBuddy Set invalidates the incremental CodeSign seal and launchd
then refuses to spawn the agent (errno 163). Without git, fall back to UTC date +
`01`. `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` are seeds only. About pane reads
these strings from the bundle; no hardcoded versions. Reference implementation:
`~/Programming/Swift/llmserverplus`.

**Icon:** `Scripts/make_icon.swift` (Swift + AppKit/CoreGraphics, no Python) renders
a simple, distinctive **fan-out glyph**: a bright stem entering from the lower-left
that splits into three branches ending in round nodes/coloured dots on a dark rounded
square background. Not an SF Symbols screenshot. The script writes every required
`AppIcon.appiconset` PNG (16/32/128/256/512, @1x/@2x as Xcode 27 expects) plus
`Contents.json`. Check the icon into `Assets.xcassets/AppIcon.appiconset`; rerun
`swift Scripts/make_icon.swift` after any style change.

---

## 8. AGENTS.md (user-facing, written in Phase 0)

New `AGENTS.md` at project root should contain:

- Purpose and repo (`git@orangepi:vds/WebhookMux.git`), follows the conventions in
  `~/Programming/Swift/AGENTS.md` (read-only reference); this project file takes
  precedence.
- Xcode 27 JSON `.xcproj` source-of-truth rule + `xcprojformatter --update`.
- Fleet versioning rule and the “write only when changed / input+output paths /
  errno 163” warning, plus “no hardcoded versions in UI”.
- Swift-only, latest Swift, Swift Testing over XCTest; no Python.
- Security rules: secrets in Keychain only, aliases in config, never print/log/token
  values, redact delivery log, loopback bind by default, no sudo anywhere.
- Architecture map (§4), config schema location (§4.2), current Ping cutover and
  local Grok wake setup (§6), signing and launchd rules.
- Build/test commands, icon regeneration command, and “update PLAN.md per phase” rule.

---

## 9. Tests (Swift Testing preferred)

Unit tests (`@Test`, `#expect`, `#require`) in `WebhookMuxTests`:

- Config Codable round-trip; invalid config rejected; atomic write leaves no temp file.
- Route matching: exact path, method not allowed, unknown path, disabled route.
- Body parsing: form-urlencoded with `+`/percent escapes; JSON flat keys; raw
  passthrough bytes.
- Template resolution: `$VAR` from form and JSON, missing var → empty with warning,
  literal, secret alias lookup (mock Keychain), JSON escaping of quotes/newlines.
- Header merge rules and per-destination overrides of method/content type.
- Retry policy: transport error, 429, 500 retried; 400/401 not retried; backoff
  capped; attempts recorded in log.
- Delivery log ring: cap 200, redaction of secret aliases/headers/bodies.
- `AppVersion` formatting from Info.plist keys (injected test bundle values).

Integration tests: start the listener in-process on an ephemeral loopback port, point
two destinations at local test sinks, POST form and JSON, assert both sinks receive
the mapped payload with the right headers, and assert `?wait=true` returns a summary.

Manual verification: `curl` to `/ping` with both form and JSON, verify Pushover and
Grok deliveries (user-owned credentials), verify log redaction and launchd status.
UI tests only if needed (stock XCTest screenshot boilerplate is acceptable).

---

## 10. Build & verification

```bash
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' build
xcodebuild -project WebhookMux.xcodeproj -scheme WebhookMux \
  -destination 'platform=macOS' \
  -only-testing:WebhookMuxTests test
xcprojformatter --update WebhookMux.xcodeproj   # after editing project.xcproj
swift Scripts/make_icon.swift                   # regenerate icon assets
```

Acceptance checks:

1. Build and all Swift Testing tests pass; zero hard-coded versions.
2. About shows `YYYY.M.D (YYYYMMDDNN, shortsha)` from Info.plist.
3. `launchctl print gui/$UID/local.vds.WebhookMux.listener` shows a running PID after
   Start, and no job after Stop; no sudo used at any point.
4. One `curl -X POST http://127.0.0.1:8789/ping` with form fields produces deliveries
   to both enabled destinations and two redacted log entries.
5. Disabling a destination stops only that delivery; enabling it resumes.
6. Secrets never appear in `config.json`, the delivery log, stdout/stderr, or git.
7. A real Ping down produces Pushover 200 and Grok Bot inbox 202, as verified on
   2026-11-30 (deliveries `9E93B5A3` and `83D85818`). Send Test Event must use
   lowercase `message` so the live field map is not empty.

---

## 11. Git + private Gitea (Phase 0 — historical)

The user performs all sudo and all credential entry. `tea` login `orangepi` already
exists on a Mac; **never print a token**. Phase 0 commands below were run in
`~/work/WebhookMux`; from Phase 1 onward the working tree is
`/Users/user/Programming/Swift/WebhookMux` (EnvoyUltra), and `~/work/WebhookMux` is only
a leftover copy:

```bash
cd ~/work/WebhookMux

# 0. Confirm the existing login (no secrets printed)
tea login list

# 1. Initialise locally and commit docs first
git init -b main
git add PLAN.md AGENTS.md README.md .gitignore
git commit -m "docs: initial plan, AGENTS.md and README"

# 2. Create the private repo on orangepi:3000 (owner vds), then connect/push
tea repos create --name WebhookMux --owner vds --private \
  --description "Small macOS SwiftUI webhook multiplexer with a local launchd listener" \
  --login orangepi
git remote add origin git@orangepi:vds/WebhookMux.git
git push -u origin main
```

If `tea repos create` reports the repo already exists, use it; do **not** pass `--init`
to create a second, empty tree over the local commit. Outcomes: private repo named
`WebhookMux` owned by `vds` on `http://orangepi:3000`, SSH remote exactly
`git@orangepi:vds/WebhookMux.git`.

---

## 12. Implementation phases (TDD per phase)

For each phase: write failing Swift Testing test → run test (red) → implement minimal
code → refactor for strict concurrency → build + test green → update this PLAN.md
(check boxes, Resume here) → small commit → push.

- [x] **Phase 0 — Docs & repo.** Stay in `~/work/WebhookMux`; write user-facing
      `AGENTS.md` (§8) and `README.md` (incl. §6 Ping setup and the `?wait=true`
      warning); add `.gitignore`; `git init -b main`; create the private Gitea repo
      and push the initial docs commit.
- [x] **Phase 1 — Xcode scaffold, versioning, icon.** Create Xcode 27 JSON
      `.xcproj`, shared scheme, `Inject Git Version` phase (§7), `AppVersion`,
      `Scripts/make_icon.swift` + `AppIcon.appiconset`, about pane with all three
      values. Verify build and version stamp; confirm no unconditional plist write.
- [x] **Phase 2 — Config & secrets.** Codable config models, atomic persistence,
      Keychain alias store, mockable secret provider, unit tests per §9.
- [x] **Phase 3 — Listener & fan-out.** `NWListener` HTTP server, route matching,
      body parsing, template resolution, concurrent fan-out, retries, redacted
      delivery log, `--listen` mode, integration tests with local sinks.
- [x] **Phase 4 — Management UI.** `MuxStore` and four panes (§5); bind config,
      secrets, log, and agent controls; no hardcoded versions.
- [x] **Phase 5 — Agent & end-to-end.** Generate plist template plus a dry-run install
      path under the repo/temp, implement start/stop/status logic and status UI; prove
      the listener with `curl` form + JSON against local test sinks. **No** permanent
      launchd bootstrap, **no** Ping webhook change, **no** live secrets. Real Ping
      cutover is gated on the user for later.
- [x] **Phase 6 — Hardening & release.** Concurrency/redaction audit, log rotation
      cap check, docs/README polish, final `xcodebuild` build + test, final commits
      and push. Record results in the Progress Log below.

---

## 13. Progress Log

- **c98 (2026-11-30):** Planning only. Wrote this PLAN.md to
  `~/work/WebhookMux/PLAN.md` because EnvoyUltra is blocked. No app code, no repo, no
  `tea`, no commits, no installs, no secrets accessed.
- **c98 / Phase 0 (2026-11-30):** Folded review notes into PLAN.md (identifier family
  `local.vds.WebhookMux`, sandbox off, Grok default-disabled, `?wait=true` warning,
  no live cutover/secrets/sudo). Wrote AGENTS.md, README.md, `.gitignore`. `tea login
  list` confirmed `orangepi` without printing tokens. `tea repos create --name
  WebhookMux --owner vds` failed with `GetOrgByName` in this CLI build, so the repo
  was created with default owner `vds` (same outcome), no `--init`. `git init -b main`,
  initial docs commit `2ed1439`, remote `git@orangepi:vds/WebhookMux.git`, pushed
  `main`. No sudo, no secrets, no Ping changes.
- **c98 / Phase 1 (2026-11-30):** Re-verified EnvoyUltra access (`READ_OK`, `WRITE_OK`)
  and moved the working tree to `/Users/user/Programming/Swift/WebhookMux`. Fixed the
  invalid `last-upgrade` value (`2730` → `27.3`) that made Xcode reject `project.xcproj`,
  added `test-host-target`/`BUNDLE_LOADER`/`TEST_HOST` so `@testable import` links, and
  implemented `AppVersion` plus a minimal app shell, `ContentView` and `AboutView`.
  `Scripts/make_icon.swift` (already fixed from `Data.appending`) regenerates the icon
  byte-for-byte. `xcodebuild` build + test green (3 tests). Built Info.plist shows
  `2026.11.30 (2026113002, b27e93b)`; no hardcoded versions. No secrets, no sudo, no
  Ping changes, no launchd install.
- **c98 / Phase 2 (2026-11-30):** Added `ConfigModels.swift` (strict `ValueSpec`
  decoding, `BodyMode`, `Destination`, `Route`, `MuxConfig`), `ConfigStore.swift`
  (validation, sample config with Grok disabled, atomic temp-file + rename, no temp
  leftovers) and `SecretProvider.swift` (Keychain service `local.vds.WebhookMux` plus
  in-memory mock). Added `ConfigTests` and `SecretProviderTests`; 13 Swift Testing
  tests pass, including secret-free sample config and rejected invalid configs. No
  live Keychain writes, no secrets, no sudo, no Ping changes.
- **c98 / Phase 3 (2026-11-30):** Added `HTTPTypes` parser + exact route matching,
  `BodyParsing` (form `+`/percent escapes, flat JSON keys, raw passthrough), `Templates`
  (literal / `$VAR` / secret aliases with form and `JSONSerialization` JSON bodies),
  `DeliveryLog` (200-entry redacted JSONL ring), `Fanout` (concurrent `URLSession`
  delivery, retries on transport/429/5xx with 0.25s/1s capped backoff) and
  `WebhookListener` (`NWListener`, immediate 202, test-only `?wait=true`, 404/405).
  `WebhookMuxApp` dispatches `--listen` to `ListenerMain` without building a scene.
  Corrected the sample Grok destination to `body.mode = json` so its JSON content type
  matches its payload (docs updated too). 38 Swift Testing tests pass, including an
  integration test using two real in-process local HTTP sinks with no live secrets.
  No Ping cutover, no launchd install, no sudo.
- **c98 / Phase 4 (2026-11-30):** Added `@Observable @MainActor MuxStore` (config
  load/save, route and destination editing, secret set/delete, log refresh, local
  `sendTestEvent` using `?wait=true`), and rebuilt `ContentView` as a
  `NavigationSplitView` with Routes (route + destination editors, literal / `$VAR` /
  secret field kinds), Secrets (masked entry), Agent (host/port, log tail) and About
  panes. No hardcoded versions — About reads `Bundle.main`. 41 Swift Testing tests
  pass, including store persistence and "secret values never enter config.json".
  No live secrets, no launchd install, no Ping change.
- **c98 / Phase 5 (2026-11-30):** Added `LaunchdAgent` with a resource plist template
  (label `local.vds.WebhookMux.listener`, `--listen --config`, `RunAtLoad`, `KeepAlive`,
  redacted stdout/stderr paths), XML-safe rendering, dry-run install to a caller-chosen
  directory, user-domain `launchctl` command builders, read-only status parsing and
  optional start/stop/restart methods (implemented, not invoked). Agent pane now shows
  dry-run install, read-only status refresh and command previews only. Added `--log`
  override to `--listen` so verification writes only under `/tmp`. Fixed a MainActor
  deadlock (`Task.detached`) and an `NWListener` EINVAL (no `requiredLocalEndpoint`
  together with `on:`). Proof: `curl -X POST /ping?wait=true` returned a 202 summary
  with two delivered results; a plain JSON `POST /ping` returned 202 immediately; both
  local sinks received the mapped form/JSON payloads with the expected headers; four
  log entries were redacted (no token, URL or header). `launchctl print` found no service
  and no plist exists in `~/Library/LaunchAgents`. 45 Swift Testing tests pass. No live
  secrets, no sudo, no Ping webhook change, no permanent launchd install.
- **c98 / Phase 6 (2026-11-30):** Final audit: all listener/core types are explicitly
  `nonisolated` and `Sendable`; UI state is `@MainActor`; the headless path uses
  `Task.detached` so it cannot deadlock the main actor; delivery entries carry only
  route/destination names, status, duration, attempts and error type — never URLs,
  headers, bodies or secret values. Verified the 200-entry ring cap and log redaction
  by tests, plus a real `curl` run whose log contained no token, URL or header. Polished
  README (dry-run agent wording, `--log` note) and PLAN (historical Phase 0 work tree).
  Final `xcodebuild` build + test green. Git `main` pushed. No live secrets, no sudo, no
  launchd bootstrap, no Ping webhook change. Real Ping cutover is gated on the user.
- **Follow-up (2026-11-30 evening Asia/Shanghai):** Documented the completed Ping
  cutover and permanent launchd listener. Updated `PLAN.md`, `README.md`,
  `AGENTS.md`, and `ConfigStore.sample()` so the intended destinations are
  Pushover (fields, lowercase `message`) and local Grok Bot passthrough to
  `http://127.0.0.1:8793/alert`. The old disabled `api.x.ai` sample destination
  is gone. Fixed `MuxStore.sendTestEvent` to post lowercase `message` (uppercase
  `MESSAGE` produced an empty Pushover body / HTTP 400 against the live map).
  Tests updated, including a case-sensitive `resolveValue` check. No live
  `config.json` or Keychain edits; listener and alert-inbox login items left
  running at that time.
- **Follow-up (2026-11-30 later evening Asia/Shanghai):** Replaced the local
  inbox wake with a direct Grok Bot JSON destination to the Cursor "Ping down
  wake" routine webhook (`Authorization` from `grok-bearer`). Added end-to-end
  fan-out tests against local HTTP sinks, including Bearer prefixing and log
  redaction of the wake key. Removed the `local.vds.WebhookMux.alertinbox`
  login item, `wait-for-alert`, and the inbox binaries. The mux listener stays.
