#!/bin/bash
# Installs Claude Code Notifier.
#
#   ./install.sh               build the app into ~/Applications and copy the hook to ~/.claude/hooks
#   ./install.sh --configure   the above, plus add the hooks to ~/.claude/settings.json (backed up first)
#   ./install.sh --test        send one banner of each kind (after you allowed notifications)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="$HOME/Applications/Claude Notify.app/Contents/MacOS/claude-notify"
hook="$HOME/.claude/hooks/notify.sh"
settings="$HOME/.claude/settings.json"

need() { command -v "$1" >/dev/null || { echo "Missing $1. $2" >&2; exit 1; }; }

if [[ "${1:-}" == "--test" ]]; then
  [[ -x "$app" ]] || { echo "Build first: ./install.sh" >&2; exit 1; }
  send() { "$app" --kind "$1" --title "$2" --subtitle "[ 𝚌𝚕𝚊𝚞𝚍𝚎-𝚌𝚘𝚍𝚎-𝚗𝚘𝚝𝚒𝚏𝚒𝚎𝚛 ]" --body "$3" --group "test-$1"; sleep 1; }
  send needs "Claude needs you" "A question or a permission prompt waits for you."
  send idle "Still waiting for you" "The question above is still unanswered."
  send done "Claude is done" "The turn ended and nothing runs in the background."
  send working "Still working (1 task)" "The turn ended, background work continues."
  send finished "Agent finished" "A background agent finished its task."
  send failed "Claude stopped: rate limited" "The turn ended on an API error."
  send context "Context at 520k" "Over 500k tokens: run /compact at a good stopping point."
  send compacted "Context compacted" "Claude compacted the session on its own."
  echo "Sent 8 banners. Nothing showed? See Troubleshooting in README.md."
  exit 0
fi

[[ "$(uname)" == Darwin ]] || { echo "macOS only." >&2; exit 1; }
need swiftc "Install the Xcode command line tools: xcode-select --install"
need jq "It ships with macOS 15+; otherwise: brew install jq"

"$here/build.sh"

mkdir -p "$(dirname "$hook")"
if [[ -f "$hook" ]] && ! cmp -s "$hook" "$here/hooks/notify.sh"; then
  cp "$hook" "$hook.bak"
  echo "Backed up your existing hook to $hook.bak"
fi
cp "$here/hooks/notify.sh" "$hook"
chmod +x "$hook"
echo "Installed the hook: $hook"

if [[ "${1:-}" == "--configure" ]]; then
  [[ -f "$settings" ]] || echo '{}' >"$settings"
  cp "$settings" "$settings.bak"
  # Append our hook to each event unless an entry already runs it; keep everything else as it is.
  jq --slurpfile ours "$here/examples/settings.hooks.json" '
    .preferredNotifChannel = "terminal_bell"
    | reduce ($ours[0].hooks | to_entries[]) as $e (.;
        .hooks[$e.key] = (
          (.hooks[$e.key] // []) as $have
          | if any($have[]?.hooks[]?; .command == "~/.claude/hooks/notify.sh") then $have
            else $have + $e.value end))
  ' "$settings.bak" >"$settings"
  echo "Added the hooks to $settings (backup: $settings.bak)"
else
  echo "Next: add the hooks to $settings (see README.md), or rerun with --configure."
fi

cat <<'EOF'

Last step, once: macOS must allow Claude Notify to show notifications.
  1. Run: ./install.sh --test
  2. A '"Claude Notify" Notifications' prompt appears top right (or in Notification Center).
     Hover it and click Allow. The first test banners are dropped until you do.
  3. Run ./install.sh --test again: eight banners should appear.
  The first click on a banner asks whether Claude Notify may control Terminal: click OK,
  so a click can select the session's tab.

The app is in ~/Applications (your home folder's Applications, not the one in Finder's sidebar).
EOF
