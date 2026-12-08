# Claude Code Notifier

macOS notifications for [Claude Code](https://code.claude.com) that tell you **why** they fired: Claude
needs you, Claude is done, a background agent finished, the turn failed on an API error, the context is
getting full, and more. Each kind has its own image, so you can tell them apart at a glance. All banners
are silent.

It is two parts:

- **`Claude Notify.app`**: a tiny macOS app (Swift, no Dock icon) that shows one notification and quits.
  Its icon is a minimal neural network; each kind adds its own coloured image on the right.
- **`hooks/notify.sh`**: a Claude Code [hook](https://code.claude.com/docs/en/hooks) script. Claude Code
  runs it on certain events (a turn ended, a permission prompt, an API error...), and it decides which
  kind of banner to send.

> Unofficial: a personal tool, not affiliated with or endorsed by Anthropic.

## What you get

| Kind | Banner |
| --- | --- |
| **Claude needs you**: a permission prompt or question dialog, a turn that ended with a question, or a background agent that needs input | ![Claude needs you](docs/images/banner-needs.png) |
| **Still waiting for you**: about a minute later, if that question is still unanswered | ![Still waiting for you](docs/images/banner-idle.png) |
| **Claude is done**: the turn ended and nothing runs in the background | ![Claude is done](docs/images/banner-done.png) |
| **Still working (N tasks)**: the turn ended while background tasks keep running | ![Still working](docs/images/banner-working.png) |
| **Agent finished**: a background agent finished its task | ![Agent finished](docs/images/banner-finished.png) |
| **Claude stopped: \<why\>**: the turn ended on an API error (rate limit, overloaded, signed out, billing) | ![Claude stopped](docs/images/banner-failed.png) |
| **Context at 520k**: the session's context passed 500k tokens (again every further 100k) | ![Context at 520k](docs/images/banner-context.png) |
| **Context compacted**: Claude compacted the session on its own | ![Context compacted](docs/images/banner-compacted.png) |

The icons, on dark and light backgrounds (app icon first):

![All icons](docs/images/icons.png)

Every banner shows the project's name as its subtitle (the repository name, also from a git worktree or a
subfolder), set as a tag like `[ 𝚖𝚢-𝚙𝚛𝚘𝚓𝚎𝚌𝚝 ]` (monospace Unicode letters in brackets) so it does not run into
the bold title above it, and banners from the same project stack together in Notification Center. **Clicking a banner
takes you back to the session:** in Apple Terminal it selects the exact tab that sent it (and raises its
window); in other terminals it brings the terminal app to the front.

## Requirements

- macOS 13 or later (built and tested on macOS 15).
- The Xcode command line tools, for the Swift compiler: `xcode-select --install` (full Xcode is not needed).
- `jq` (included in macOS 15; on older macOS: `brew install jq`).
- Claude Code with hook support (tested with 2.1.339).

## Install

```bash
git clone https://github.com/rayaqin/claude-code-notifier.git
cd claude-code-notifier
./install.sh --configure
```

That:

1. **builds the app** into `~/Applications/Claude Notify.app` (draws the icons, compiles the Swift code,
   signs it for local use and registers it with macOS). This is the Applications folder **in your home
   folder**, not the one in Finder's sidebar (that is the system-wide `/Applications`); installing there
   needs no administrator password. Open it with `open ~/Applications`. You never need to open the app
   yourself: the hook starts it for each banner.
2. **copies the hook** to `~/.claude/hooks/notify.sh` (an existing different file is saved as `notify.sh.bak`);
3. with `--configure`, **adds the hooks** to `~/.claude/settings.json`: it backs the file up to
   `settings.json.bak` first, keeps every hook you already have, and adds nothing twice, so rerunning it is
   safe. It also sets Claude Code's own notifier to the **terminal bell**
   (`preferredNotifChannel: terminal_bell`): that still badges Terminal's Dock icon and marks the session's
   tab, but never shows a second banner next to Claude Notify's.

Without `--configure`, add the contents of [`examples/settings.hooks.json`](examples/settings.hooks.json)
to `~/.claude/settings.json` yourself.

### Allow notifications (once)

macOS has to allow the new app to show notifications, and it **silently drops** every banner until then:
no error, no badge, and the app is not even listed in System Settings yet.

1. Run `./install.sh --test`.
2. A **"Claude Notify" Notifications** prompt appears in the top-right corner (or in Notification Center if
   it already slid away). **Hover over it** to reveal its buttons, and click **Allow**.
3. Run `./install.sh --test` again: eight banners, one of each kind, should appear.
4. **Recommended:** in **System Settings → Notifications → Claude Notify**, change the style from
   **Banners** to **Alerts**. A banner disappears after about 5 seconds (macOS fixes that time; no app can
   change it), which is often too quick to click. An alert stays until you click or close it.

The first time you **click** a banner, macOS also asks whether **Claude Notify may control Terminal**:
click **OK**. That is what lets it select the session's tab (it can be changed later in System Settings →
Privacy & Security → Automation). If you decline, clicks still bring Terminal to the front, just not the
exact tab.

**Keep the terminal bell silent** (optional, to match the silent banners): in Terminal, open
**Settings → Profiles → Advanced** and, under **Bell**, turn off **Audible bell** for your profile. Keep
**Badge app icon** on: that is the Dock badge.

No restart is needed: Claude Code reloads hooks when `settings.json` changes, and the script and app start
fresh for every banner. A session that does not pick up the new events can be reloaded with
`claude --resume`.

## Settings

- **How long notifications stay:** a banner disappears after about 5 seconds, and no app can change that.
  Choose **Alerts** in **System Settings → Notifications → Claude Notify** to keep each one until you click
  or close it (step 4 above). Missed ones wait in Notification Center either way.
- **Context limit:** set `CLAUDE_NOTIFY_CONTEXT_LIMIT` (default `500000` tokens) in your environment.
- **Colours and symbols:** edit `src/icons.swift`, then rerun `./build.sh`.
- **Rules:** edit `hooks/notify.sh` (each kind's rule is documented at its top) and copy it to
  `~/.claude/hooks/notify.sh`, or edit that copy directly.
- **Pause:** write a Unix time to `~/.claude/hooks/state/paused-until` and no banner is sent until then;
  the pause lapses on its own. For example, 10 minutes of quiet while you take screenshots:
  `mkdir -p ~/.claude/hooks/state && echo $(($(date +%s) + 600)) > ~/.claude/hooks/state/paused-until`.
- **Dry run:** `NOTIFY_DRY_RUN=1` prints the decision instead of showing a banner:

  ```bash
  printf '%s' '{"hook_event_name":"Stop","cwd":"'"$PWD"'","last_assistant_message":"All done.","background_tasks":[]}' \
    | NOTIFY_DRY_RUN=1 ~/.claude/hooks/notify.sh
  # done | Claude is done | [ 𝚌𝚕𝚊𝚞𝚍𝚎-𝚌𝚘𝚍𝚎-𝚗𝚘𝚝𝚒𝚏𝚒𝚎𝚛 ] | All done. | sound=none
  ```

## How each kind is decided

| Kind | Claude Code event | Rule |
| --- | --- | --- |
| needs | `Notification` (`permission_prompt`, `elicitation_dialog`, `elicitation_url_dialog`, `agent_needs_input`), or `Stop` | A dialog waits for you, or the last 400 characters of the turn's final message contain a `?`. |
| idle | `Notification` (`idle_prompt`) | Claude Code sends this about 60 s after **any** unanswered turn; the hook only passes it on when that turn was a "needs". |
| done | `Stop` | No background task is still running. |
| working | `Stop` | At least one background task is still running. |
| finished | `SubagentStop` | Only when the finishing agent is listed in the session's `background_tasks` (a background agent); helper agents inside a turn are skipped. |
| failed | `StopFailure` | Fires instead of `Stop` when the turn ended on an API error; the title names the error. |
| context | `Stop` | The latest usage in the session transcript (input + cache tokens) is over the limit; once per further 100k, reset after a compaction. |
| compacted | `PostCompact` (matcher `auto`) | An automatic compaction; your own `/compact` is not announced. |

State (the last banner per session, the context warnings already sent) lives in `~/.claude/hooks/state/`.

## Troubleshooting

- **Nothing shows, no error.** macOS has not allowed Claude Notify yet: see *Allow notifications*. Also
  check that no Focus mode (Do Not Disturb and so on) is on.
- **The icon looks old after a rebuild.** macOS caches app icons. `killall NotificationCenter` restarts the
  process that draws notifications (it comes straight back; nothing is lost).
- **A session never says "done", only "Still working".** It has a long-running background task (a dev
  server, for example); every turn then ends while that task runs.
- **A click brings Terminal forward but not the right tab.** Claude Notify is not allowed to control
  Terminal: turn it on under System Settings → Privacy & Security → Automation → Claude Notify → Terminal.
  After a rebuild macOS may ask again, because the app's local signature changes. If the session's tab was
  closed, Terminal just comes to the front.
- **No banner when a background shell command finishes.** Claude Code has no hook event for that; you get
  the banner when Claude next ends a turn.

## Update

```bash
cd claude-code-notifier
git pull
./install.sh
```

The rebuild keeps your notification permission. macOS may ask again whether Claude Notify may control
Terminal, because the locally signed app changes with each build.

## Uninstall

```bash
rm -rf ~/Applications/"Claude Notify.app" ~/.claude/hooks/notify.sh ~/.claude/hooks/state
```

Then remove the `notify.sh` hook entries from `~/.claude/settings.json`, and `preferredNotifChannel` if you
want Claude Code's own notifications back as before (or restore `settings.json.bak`).

## Building one yourself with an LLM

[`LLM_BUILD_GUIDE.md`](LLM_BUILD_GUIDE.md) is a complete specification for a coding agent to rebuild this
exact app and hook from scratch, including the macOS pitfalls found while building it.
