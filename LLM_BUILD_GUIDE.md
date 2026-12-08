# LLM build guide: Claude Code Notifier

This is a complete specification for a coding agent to build this project from scratch, so that the
result matches this repository: the same app, the same eight notification kinds, the same icons, the same
rules. The files in this repository are the reference implementation; when this guide and the code
disagree, the code wins. Read the whole guide before writing anything: section 7 lists pitfalls that cost
real debugging time.

## 1. Goal and constraints

Build macOS notifications for Claude Code that say why they fired, with a distinct image per kind.

- macOS only (13+). No third-party dependencies: Swift (Xcode command line tools), `jq`, `bash`, and the
  system tools `iconutil`, `codesign`, `lsregister`.
- Two parts: a minimal macOS app that shows exactly one notification per launch and quits, and a Claude
  Code hook script that decides which notification to send.
- **Every banner is silent.** No sounds anywhere, including any fallback.
- The app icon is shown on the left of every banner (macOS always shows the sending app's icon there). The
  per-kind image is a notification **attachment**, shown on the right.
- Do not try to colour the banner background or change how long a banner stays: macOS draws banners itself
  and offers neither. (Banners last about 5 s; the user can pick the "Alerts" style in System Settings.)

## 2. Layout

```
src/main.swift        the notifier app (one file)
src/icons.swift       draws the app icon set and the kind images (run as a script at build time)
build.sh              builds, bundles, signs and registers ~/Applications/Claude Notify.app
install.sh            build + copy the hook (+ --configure merges settings.json, --test sends 8 banners)
hooks/notify.sh       the Claude Code hook script (installed to ~/.claude/hooks/notify.sh)
examples/settings.hooks.json   the hook configuration
```

## 3. The app (`src/main.swift`)

Command line:

```
claude-notify --kind <kind> --title T [--subtitle S] [--body B] [--group G] [--activate <bundle id>] [--tty /dev/ttysNNN] [--sound]
```

- Parse `--key value` pairs; `--sound` is a flag. (The hook never passes `--sound`; keep the flag so the
  app stays general.)
- `NSApplication` with activation policy `.accessory`; an `NSApplicationDelegate` that is also the
  `UNUserNotificationCenterDelegate`. Set `UNUserNotificationCenter.current().delegate` in
  `applicationDidFinishLaunching`.
- **Without `--kind`** (macOS relaunched the app because a banner was clicked): do nothing but wait for
  `didReceive response`; quit after 5 s as a safety net.
- **With `--kind`:** `requestAuthorization(options: [.alert, .sound])`. If not granted, print
  `claude-notify: notifications not allowed (...)` to stderr and `exit(2)`. Otherwise build a
  `UNMutableNotificationContent`: `title`, `subtitle` (if non-empty), `body`, `sound = .default` only with
  `--sound`, `threadIdentifier = --group` (stacks one project's banners together), `userInfo["activate"] =
  --activate`, `userInfo["tty"] = --tty`, and the kind's image as an attachment. Add a `UNNotificationRequest` with a UUID identifier
  and no trigger; in the completion handler print any error and `exit(0)` or `exit(1)`.
- **Attachment:** the image is `Contents/Resources/kind-<kind>.png`. Copy it to a temporary file first
  (`FileManager.temporaryDirectory/claude-notify-<uuid>.png`): the system **moves** an attachment's file
  into its own store, which would delete it from the app bundle. Pass
  `UNNotificationAttachmentOptionsTypeHintKey: UTType.png.identifier`. A missing image means no attachment,
  not a failure.
- `willPresent`: return `[.banner, .list, .sound]`.
- `didReceive response` (a click): when `activate` is `com.apple.Terminal` and a `tty` is stored, run this
  AppleScript through `NSAppleScript` (refuse a tty that does not start with `/dev/tty` or contains a
  quote): for each window `w`, for each tab `t` of `w`: if `tty of t` is the stored tty, `set miniaturized
  of w to false`, `set selected of t to true`, `set index of w to 1`, `activate`, `return true`; after the
  loops `return false`. If it did not return true (the tab is gone, or Automation was denied), or the
  terminal is not Apple Terminal, `openApplication(at:configuration:)` the `activate` bundle id instead.
  Call the completion handler; terminate after 0.5 s.

## 4. The icons (`src/icons.swift`)

One visual language for everything: **round-capped lines joined by round nodes (filled circles), one colour
per image, transparent background, no tile or backdrop.** The app icon is a minimal neural network; each
kind is a **distinct symbol** built from the same lines and nodes. Do not make the kind images variations
of the network (they must not all look like networks), and do not use filled SF Symbols on coloured tiles
(they look like icons from a different app).

Draw with AppKit into an `NSBitmapImageRep` (RGBA, transparent). Use unit coordinates (0...1, y up) scaled
by the canvas size `s`. Line widths below are fractions of `s`; at 16 and 32 px multiply line widths by 1.8
so they stay visible. Lines: `lineCapStyle = .round`, `lineJoinStyle = .round`.

**App icon**: colour `#8E8E93`. Layers at x = 0.18 (y 0.3, 0.5, 0.7), x = 0.5 (y 0.2, 0.4, 0.6, 0.8),
x = 0.82 (y 0.5). Connect every node of each layer to every node of the next with lines of width 0.018 at
alpha 0.55. Nodes radius 0.06; the output node radius 0.085. Render sizes 16, 32, 128, 256, 512 and their
@2x into `AppIcon.iconset/icon_<n>x<n>[@2x].png`, then `iconutil -c icns`.

**Kind images**: 256 × 256 PNG each, `kind-<kind>.png`.

| Kind | Colour | Drawing |
| --- | --- | --- |
| needs | `#F59E0B` | Question mark: path from (0.33, 0.66), arc centre (0.5, 0.66) radius 0.17 from 180° to -45° clockwise, then a curve to (0.5, 0.42) (control points (0.56, 0.5), (0.5, 0.48)); width 0.06. Nodes r 0.07 at (0.33, 0.66) and (0.5, 0.42); the dot is a node r 0.075 at (0.5, 0.2). |
| idle | `#F59E0B` | Ring: circle in rect (0.14, 0.14, 0.72, 0.72), width 0.025, alpha 0.45; node r 0.06 at (0.5, 0.86). Inside, a small question mark: from (0.41, 0.58), arc centre (0.5, 0.58) r 0.09 from 180° to -45° clockwise, curve to (0.5, 0.45) (controls (0.53, 0.49), (0.5, 0.48)), width 0.045; nodes r 0.045 at both ends, dot r 0.05 at (0.5, 0.33). |
| done | `#22C55E` | Checkmark polyline (0.2, 0.5) → (0.41, 0.29) → (0.8, 0.7), width 0.06; nodes r 0.075 at all three points. |
| working | `#3B82F6` | Spinner: ring rect (0.2, 0.2, 0.6, 0.6), width 0.018, alpha 0.35; 8 nodes r 0.07 on a circle centre (0.5, 0.5) radius 0.3, starting at 90° and going clockwise in 45° steps, alpha 1.0, 0.9, ... 0.3. |
| finished | `#3B82F6` | The spinner completed: ring width 0.03, alpha 0.7; the same 8 nodes all alpha 1; a centre node r 0.09. |
| failed | `#EF4444` | ✕: lines (0.25, 0.25)–(0.75, 0.75) and (0.25, 0.75)–(0.75, 0.25), width 0.06; nodes r 0.075 at the four ends. |
| context | `#A855F7` | Gauge, nearly full: centre (0.5, 0.42), radius 0.32. Arc from 210° to -30° clockwise, width 0.018, alpha 0.4. 9 nodes r 0.055 along it at 210° − i·30° (i = 0...8), alpha 1 for i ≤ 6, else 0.3. Needle: line width 0.05 from the centre to radius 0.72·r at the angle of node 6; centre node r 0.075. |
| compacted | `#A855F7` | The same gauge, nearly empty: filled up to node 1, needle on node 1. |

## 5. Build (`build.sh`)

1. `swift src/icons.swift <tmp>` (draws `AppIcon.iconset/` and `kind-*.png`).
2. `iconutil -c icns <tmp>/AppIcon.iconset -o <tmp>/AppIcon.icns`.
3. `swiftc -O -o <tmp>/claude-notify src/main.swift`.
4. Recreate `~/Applications/Claude Notify.app`: `Contents/MacOS/claude-notify`, `Contents/Resources/`
   (`AppIcon.icns`, `kind-*.png`), and `Contents/Info.plist` with: `CFBundleIdentifier`
   `local.claude-notify`, `CFBundleName` and `CFBundleDisplayName` `Claude Notify`, `CFBundleExecutable`
   `claude-notify`, `CFBundleIconFile` `AppIcon`, `CFBundlePackageType` `APPL`, `CFBundleShortVersionString`
   `1.0`, `CFBundleVersion` `1`, `LSMinimumSystemVersion` `13.0`, `LSUIElement` true (no Dock icon), and `NSAppleEventsUsageDescription`
   (the text macOS shows when the app first asks to control Terminal; without it the request is refused).
5. `codesign --force --sign - <app>` (ad-hoc signing is enough for local notifications).
6. `lsregister -f <app>` (`/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister`),
   so macOS can relaunch the app when a banner is clicked.

Run the binary inside the bundle directly (`.../Contents/MacOS/claude-notify --kind ...`); the bundle's
`Info.plist` gives it its identity.

## 6. The hook (`hooks/notify.sh`)

Bash; reads the hook's JSON from stdin once (`input=$(cat)`); uses `jq` for every field. Always `exit 0`
(a hook must never break Claude Code).

**Shared parts**

- Pause: if `~/.claude/hooks/state/paused-until` holds a Unix time later than now, `exit 0` before
  anything else (no banner; the pause lapses on its own).
- `project`: `basename` of `cwd`, unless `git -C "$cwd" rev-parse --path-format=absolute --git-common-dir`
  ends in `/.git`, then the basename of that directory's parent (so a worktree or subfolder still shows the
  main repository's name).
- `activate`: `$__CFBundleIdentifier` (macOS sets it for processes started from an app: the terminal);
  else map `TERM_PROGRAM` (`Apple_Terminal` → `com.apple.Terminal`, `iTerm.app` →
  `com.googlecode.iterm2`, `vscode` → `com.microsoft.VSCode`, `ghostty` → `com.mitchellh.ghostty`).
- `tty`: walk up from `$PPID` with `ps -o tty= -p <pid>` (then `ps -o ppid=`), at most 6 steps, and take
  the first value that is not `??`, as `/dev/<value>`. The hook itself has no terminal; the `claude`
  process above it has the tab's. Pass it as `--tty`.
- `summary`: the message's last paragraph (`awk` with `RS=""`), leading markdown markers stripped, `*` and
  `` ` `` removed, whitespace collapsed, cut to 140 characters.
- `send <kind> <title> <body>`: with `NOTIFY_DRY_RUN` set, print
  `<kind> | <title> | <tag> | <body> | sound=none` and return. Otherwise run the app with `--kind`,
  `--title`, `--subtitle <tag>`, `--body`, `--group <project>`, `--activate` (if known), **never
  `--sound`**. If the app is missing or fails, fall back to `osascript display notification` with title,
  subtitle (the tag) and body, without a sound.
- `tag`: the project name as `[ <name> ]` with ASCII letters and digits mapped to Unicode's monospace
  alphanumerics (`a-z` from U+1D68A, `A-Z` from U+1D670, `0-9` from U+1D7F6; other characters unchanged),
  so it stands apart from the title: macOS draws title and subtitle in the same bold font and takes no
  styling. `--group` keeps the plain project name.
- State in `~/.claude/hooks/state/`: `last-<session_id>` holds the last turn-end banner as
  `kind<TAB>body`; `context-<session_id>` holds the last context bucket warned about.

**Events and kinds**

| Event | Kind and rule |
| --- | --- |
| `Notification`, `notification_type` `idle_prompt` | **idle** "Still waiting for you", body = the stored body, **only if** `last-<session>` says `needs`. Claude Code sends `idle_prompt` about 60 s after ANY unanswered turn, so without this check it would trail nearly every "done". |
| `Notification`, `agent_needs_input` | **needs** "An agent needs you", body = `message`. |
| `Notification`, other types | **needs** "Claude needs you", body = `message`. |
| `Stop` | If the last 400 characters of `last_assistant_message` contain `?`: **needs** "Claude needs you". Else if any `background_tasks` entry has `status` `running` (missing status counts as running): **working** "Still working (N task[s])". Else **done** "Claude is done". Body = `summary` of the message. Store the kind and body in `last-<session>`. Then run the context check. |
| `StopFailure` (fires instead of `Stop` on an API error) | **failed** "Claude stopped: <why>", `why` from `error`: `rate_limit` → rate limited; `server_error` → API overloaded or down; `authentication_failed`, `oauth_org_not_allowed` → signed out; `billing_error`, `account_on_hold` → account or billing problem; `max_output_tokens` → reply too long; anything else → API error. Body = `error_details`, else `summary` of `last_assistant_message`. Store `failed` in `last-<session>`. |
| `PostCompact` (configured with matcher `auto`) | Delete `context-<session>`; **compacted** "Context compacted", body "Claude compacted the session on its own. Check it still has the plan." |
| `SubagentStop` | Find the entry in `background_tasks` whose `id` equals `agent_id` and whose `type` is `subagent`. Only if found: **finished** "Agent finished", body = that entry's `description`. (This event also fires for helper agents that run inside a turn; those are not in `background_tasks`, which is how they are skipped. Verified with a captured payload.) |

**Context check** (after `Stop`): tokens = for the last `assistant` line in the last 400 lines of
`transcript_path` that has `.message.usage`: `input_tokens + cache_creation_input_tokens +
cache_read_input_tokens` (missing fields = 0). Limit = `CLAUDE_NOTIFY_CONTEXT_LIMIT` or 500000. Under the
limit: delete `context-<session>`. Over it: bucket = tokens / 100000; if bucket > the stored bucket, store
it and send **context** "Context at <tokens/1000>k", body "Over <limit/1000>k tokens: run /compact at a
good stopping point." This is a separate banner, in addition to the turn's own.

**Configuration** (`~/.claude/settings.json`): `preferredNotifChannel: "terminal_bell"` (Claude Code's own
notifier then only rings the terminal bell, which badges Terminal's Dock icon and tab without a second
banner; do not use `notifications_disabled`, which also removes that badge) and the hook entries in `examples/settings.hooks.json`: `Stop`,
`StopFailure`, `PostCompact` (matcher `auto`), `SubagentStop`, and `Notification` with matcher
`permission_prompt|elicitation_dialog|elicitation_url_dialog|idle_prompt|agent_needs_input`, each running
`~/.claude/hooks/notify.sh` with timeout 10. When merging into an existing file, append to each event's
list and never duplicate an entry that already runs the script.

## 7. Pitfalls (each one happened)

1. **macOS silently drops banners from an app that was never allowed.** `osascript` and the app both
   report success, nothing shows, and the app is not even listed in System Settings → Notifications. The
   permission prompt only appears when the app itself asks. For the app: the first
   `requestAuthorization` returns "not allowed" immediately while the prompt appears as a separate banner;
   the user must **hover** it to reveal **Allow**. Tell the user this explicitly; do not debug the script
   when nothing shows.
2. `osascript display notification` is credited to **Script Editor** and cannot set an icon; that is why a
   dedicated app exists. (If you ever need the Script Editor fallback to work, the user must run a
   `display notification` once inside Script Editor itself to get its permission prompt.)
3. Multi-layer SF Symbols (for example `questionmark.bubble.fill`) drawn with a single palette colour lose
   their inner glyph (white on white). The current design draws its own paths and avoids SF Symbols.
4. Attachment files are moved, not copied, by the system: always attach a temporary copy.
5. macOS caches app icons: after changing the icon, `killall NotificationCenter` (safe; it restarts).
6. `idle_prompt` and `SubagentStop` are both much broader than their names suggest; see the rules above.
7. Banner text: keep bodies to two lines (about 70 characters); a third line is cut off in the banner.
8. There is no hook event for a finished background shell command (`run_in_background`).
9. Selecting a Terminal tab needs the Automation permission (a one-time "may control Terminal" prompt on
   the first click). The app is ad-hoc signed, so macOS may ask again after a rebuild.

## 8. Verify

1. `./build.sh` succeeds; `~/Applications/Claude Notify.app` exists.
2. Allow notifications as in pitfall 1, then `./install.sh --test`: eight banners, each with the grey
   network on the left and its own image on the right, no sound.
3. Dry runs (`NOTIFY_DRY_RUN=1`, JSON on stdin via `printf '%s'`; zsh `echo` mangles `\n`), expected
   first fields of the output:
   - `Stop` with message "Which one?" → `needs`; with "All pushed." and no tasks → `done`; with two running
     tasks → `working | Still working (2 tasks)`.
   - `Notification` `idle_prompt` after a `done` → nothing; after a `needs` → `idle` with the question.
   - `StopFailure` `rate_limit` → `failed | Claude stopped: rate limited`.
   - `PostCompact` `auto` → `compacted`.
   - `SubagentStop` whose `agent_id` is in `background_tasks` as `subagent` → `finished`; not listed →
     nothing.
   - `Stop` with a transcript whose last usage sums to 520000 → `done`, then `context | Context at 520k`;
     the same again → only `done`.
   - From a subfolder of a git worktree, the project field is the main repository's name.
