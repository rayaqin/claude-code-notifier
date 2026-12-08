#!/bin/bash
# Claude Code notifications that say why they fired (wired in ~/.claude/settings.json, which sets
# Claude Code's own notifier to preferredNotifChannel: terminal_bell, so it only badges the terminal and
# never shows a second banner). Banners are sent by
# ~/Applications/Claude Notify.app (source and build script: the claude-code-notifier repo), which shows each
# kind's coloured image on the right; without the app it falls back to a plain osascript banner.
#
# Every banner is silent. The kinds (each with its own image, drawn in src/icons.swift of the claude-code-notifier repo):
#   needs      "Claude needs you"         permission prompt or question dialog, a turn whose last
#              / "An agent needs you"     message asks something ("?" near its end), or a background
#                                         agent that needs input (agent_needs_input).
#   idle       "Still waiting for you"    idle_prompt (~60 s after a turn, no reply), sent only when
#                                         that turn ended with a question (state: last-<session>).
#   done       "Claude is done"           a turn ended and nothing still runs in the background.
#   working    "Still working (N tasks)"  a turn ended while background tasks run, nothing asked.
#   finished   "Agent finished"           SubagentStop of a BACKGROUND agent (one listed in
#                                         background_tasks); helpers inside a turn are skipped.
#   failed     "Claude stopped: <why>"    StopFailure: the turn ended on an API error (rate limit,
#                                         overloaded, signed out, billing...).
#   context    "Context at 520k"          a turn ended with the context over CLAUDE_NOTIFY_CONTEXT_LIMIT
#                                         tokens (default 500000): once per further 100k, reset when
#                                         a compaction brings it back under. A separate banner.
#   compacted  "Context compacted"        PostCompact with trigger auto (wired with matcher "auto").
#
# Input: the hook's JSON on stdin (Stop: background_tasks, last_assistant_message, cwd,
# transcript_path, session_id; Notification: message, cwd).

input=$(cat)
# Paused: ~/.claude/hooks/state/paused-until holds a Unix time; until then no banner is sent (it lapses
# on its own). For example, to keep the screen free while taking a screenshot.
paused_until=$(cat "$HOME/.claude/hooks/state/paused-until" 2>/dev/null || echo 0)
[[ "$paused_until" =~ ^[0-9]+$ ]] && (($(date +%s) < paused_until)) && exit 0
field() { jq -r ".$1 // empty" <<<"$input"; }
event=$(field hook_event_name)
cwd=$(field cwd)
app="$HOME/Applications/Claude Notify.app/Contents/MacOS/claude-notify"
state_dir="$HOME/.claude/hooks/state"
limit=${CLAUDE_NOTIFY_CONTEXT_LIMIT:-500000}

# The repository's name, also from a worktree or a subfolder (the main checkout's folder name).
project=$(basename "$cwd")
common=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
[[ "$common" == */.git ]] && project=$(basename "$(dirname "$common")")

# The project as a tag that stands apart from the title right above it. macOS draws the title and the
# subtitle in the same bold font and takes no styling, so the name is set in Unicode's monospace letters
# and digits (other characters stay as they are) inside brackets: "[ 𝚖𝚢-𝚙𝚛𝚘𝚓𝚎𝚌𝚝 ]".
tag="[ $(perl -CS -pe 's/([a-z])/chr(0x1D68A + ord($1) - 97)/ge; s/([A-Z])/chr(0x1D670 + ord($1) - 65)/ge;
  s/([0-9])/chr(0x1D7F6 + ord($1) - 48)/ge' <<<"$project") ]"

# The app that hosts the session (the terminal), brought forward when a banner is clicked.
activate=${__CFBundleIdentifier:-}
if [[ -z "$activate" ]]; then
  case "${TERM_PROGRAM:-}" in
    Apple_Terminal) activate=com.apple.Terminal ;;
    iTerm.app) activate=com.googlecode.iterm2 ;;
    vscode) activate=com.microsoft.VSCode ;;
    ghostty) activate=com.mitchellh.ghostty ;;
  esac
fi

# The terminal device of the Claude Code session (/dev/ttysNNN): the first process up the tree that has
# one (the hook itself runs without a terminal; the claude process above it has the tab's). A click on
# the banner selects the Apple Terminal tab on that device.
session_tty() {
  local pid=$PPID tty
  for _ in 1 2 3 4 5 6; do
    tty=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
    [[ -n "$tty" && "$tty" != "??" ]] && { echo "/dev/$tty"; return; }
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    [[ -z "$pid" || "$pid" -le 1 ]] && return
  done
}
tty=$(session_tty)

# The last paragraph of a message, on one line, cut to fit a banner.
summary() {
  awk 'BEGIN { RS = ""; } { last = $0 } END { print last }' <<<"$1" |
    sed -E 's/^[[:space:]]*([#>]+|[-*]|[0-9]+\.)[[:space:]]+//' |
    tr '\n' ' ' | sed -E 's/[*`]+//g; s/  +/ /g; s/^ //; s/ $//' | cut -c1-140
}

# send <kind> <title> <body>. Every banner is silent by design: the sound
# argument some callers still pass is ignored.
send() {
  local kind=$1 title=$2 body=${3:-$2} sound=""
  if [[ -n "${NOTIFY_DRY_RUN:-}" ]]; then
    printf '%s | %s | %s | %s | sound=%s | tty=%s\n' "$kind" "$title" "$tag" "$body" "${sound:-none}" "${tty:-none}"
    return
  fi
  if [[ -x "$app" ]]; then
    local args=(--kind "$kind" --title "$title" --subtitle "$tag" --body "$body" --group "$project")
    [[ -n "$sound" ]] && args+=(--sound)
    [[ -n "$activate" ]] && args+=(--activate "$activate")
    [[ -n "$tty" ]] && args+=(--tty "$tty")
    "$app" "${args[@]}" >/dev/null 2>&1 && return
  fi
  local script='on run argv
  if item 4 of argv is "" then
    display notification (item 1 of argv) with title (item 2 of argv) subtitle (item 3 of argv)
  else
    display notification (item 1 of argv) with title (item 2 of argv) subtitle (item 3 of argv) sound name "Glass"
  end if
end run'
  osascript -e "$script" "$body" "$title" "$tag" "$sound" >/dev/null 2>&1
}

# The context size of the latest model call (prompt + cache), from the transcript.
context_tokens() {
  local transcript
  transcript=$(field transcript_path)
  [[ -f "$transcript" ]] || return
  tail -n 400 "$transcript" |
    jq -R 'fromjson? | select(.type == "assistant") | .message.usage // empty
      | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' |
    tail -n 1
}

# Warn once per 100k past the limit; forget the session's warnings once it is back under.
check_context() {
  local session tokens bucket marker last
  session=$(field session_id)
  tokens=$(context_tokens)
  [[ -n "$session" && "$tokens" =~ ^[0-9]+$ ]] || return
  marker="$state_dir/context-$session"
  if ((tokens < limit)); then
    rm -f "$marker"
    return
  fi
  bucket=$((tokens / 100000))
  last=$(cat "$marker" 2>/dev/null || echo 0)
  ((bucket > last)) || return
  mkdir -p "$state_dir" && echo "$bucket" >"$marker"
  send context "Context at $((tokens / 1000))k" "Over $((limit / 1000))k tokens: run /compact at a good stopping point."
}

# The session's last turn-end banner (kind<TAB>body), so idle_prompt can tell a waiting question apart
# from an ordinary finished turn.
remember() {
  local session
  session=$(field session_id)
  [[ -n "$session" ]] && mkdir -p "$state_dir" && printf '%s\t%s\n' "$1" "$2" >"$state_dir/last-$session"
}
recall() { cat "$state_dir/last-$(field session_id)" 2>/dev/null; }

# StopFailure's error type, in words.
failure_reason() {
  case "$1" in
    rate_limit) echo "rate limited" ;;
    server_error) echo "API overloaded or down" ;;
    authentication_failed | oauth_org_not_allowed) echo "signed out" ;;
    billing_error | account_on_hold) echo "account or billing problem" ;;
    max_output_tokens) echo "reply too long" ;;
    *) echo "API error" ;;
  esac
}

case "$event" in
  Notification)
    case "$(field notification_type)" in
      idle_prompt)
        # Sent ~60 s after ANY finished turn; only a question that is still open earns a reminder.
        IFS=$'\t' read -r last_kind last_body < <(recall)
        [[ "$last_kind" == needs ]] && send idle "Still waiting for you" "$last_body"
        ;;
      agent_needs_input) send needs "An agent needs you" "$(field message)" ;;
      *) send needs "Claude needs you" "$(field message)" ;;
    esac
    ;;
  Stop)
    message=$(field last_assistant_message)
    running=$(jq '[(.background_tasks // [])[] | select((.status // "running") == "running")] | length' <<<"$input")
    body=$(summary "$message")
    # The end of the message: a question there is one for the user (a short message is all "end").
    start=$((${#message} > 400 ? ${#message} - 400 : 0))
    if [[ "${message:$start}" == *"?"* ]]; then
      send needs "Claude needs you" "$body"
      remember needs "$body"
    elif ((running > 0)); then
      send working "Still working ($running task$( ((running > 1)) && echo s))" "$body"
      remember working "$body"
    else
      send done "Claude is done" "$body"
      remember done "$body"
    fi
    check_context
    ;;
  StopFailure)
    # Fires instead of Stop when the turn ended on an API error.
    detail=$(field error_details)
    [[ -z "$detail" ]] && detail=$(summary "$(field last_assistant_message)")
    send failed "Claude stopped: $(failure_reason "$(field error)")" "$detail"
    remember failed "$detail"
    ;;
  PostCompact)
    # Wired for trigger "auto" only: a compaction you did not ask for.
    rm -f "$state_dir/context-$(field session_id)"
    send compacted "Context compacted" "Claude compacted the session on its own. Check it still has the plan."
    ;;
  SubagentStop)
    # Fires for every subagent; only one listed among the session's background tasks ran in the
    # background (a helper inside a turn is not listed). Its description says what it was.
    agent=$(field agent_id)
    task=$(jq -r --arg id "$agent" \
      '[(.background_tasks // [])[] | select(.id == $id and .type == "subagent")][0].description // empty' <<<"$input")
    [[ -n "$task" ]] && send finished "Agent finished" "$task"
    ;;
esac
exit 0
