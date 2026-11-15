#!/bin/sh
# Callsign's Claude Code hook. Installed by `bun run hooks:install`.
#
#   callsign-hook.sh event   Posts the hook's JSON to the daemon and prints the daemon's answer (SessionStart gets
#                            the voice-line instruction back). Never fails the session: if the daemon is down, it
#                            prints {} and exits 0.
#   callsign-hook.sh stop    A second Stop hook, run with asyncRewake (the first, in event mode, reports the turn).
#                            Waits in the background for a spoken reply. When one arrives it prints it to stderr
#                            and exits 2, which wakes the session with it. Exits 0 quietly when the session moves on or the daemon is gone.

PORT="${CALLSIGN_PORT:-7717}"
BASE="http://127.0.0.1:$PORT"
mode="${1:-event}"

payload=$(cat)
[ -n "$payload" ] || { printf '{}\n'; exit 0; }

post_event() {
  curl -s -m 5 -X POST "$BASE/hook/event" \
    -H 'content-type: application/json' \
    -H "x-orca-pane: ${ORCA_PANE_KEY:-}" \
    -H "x-orca-tab: ${ORCA_TAB_ID:-}" \
    --data-binary "$payload" 2>/dev/null
}

if [ "$mode" = "event" ]; then
  out=$(post_event)
  case "$out" in "{"*) printf '%s\n' "$out" ;; *) printf '{}\n' ;; esac
  exit 0
fi

# mode = stop
# Wait only in sessions that live on after the turn: an Orca chat or an interactive terminal (attended). A headless
# `claude -p` waits for its background hooks before it exits, so a waiter there would keep it running for nothing;
# the same goes for sessions an agent starts inside another session. An Orca chat (ORCA_STRUCTURED_SESSION) always
# waits: its hooks see CLAUDE_CODE_CHILD_SESSION=1 and attended=0 too, yet it stays open as a tab.
if [ "${ORCA_STRUCTURED_SESSION:-}" != "1" ]; then
  [ "${CLAUDE_CODE_CHILD_SESSION:-}" = "1" ] && exit 0
  if [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" != "1" ] && [ "${CLAUDE_CODE_ENTRYPOINT:-}" != "orca" ]; then
    exit 0
  fi
fi
session=$(printf '%s' "$payload" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
[ -n "$session" ] || exit 0

turn="$$-$(date +%s)"
tmp="${TMPDIR:-/tmp}/callsign-wait-$$"
trap 'rm -f "$tmp"' EXIT
fails=0
while :; do
  code=$(curl -s -m 330 -o "$tmp" -w '%{http_code}' "$BASE/hook/wait?session=$session&turn=$turn&timeout=300" 2>/dev/null)
  case "$code" in
    200) cat "$tmp" >&2; exit 2 ;;
    204) fails=0 ;;
    410) exit 0 ;;
    000) exit 0 ;;   # the daemon isn't running
    *)
      fails=$((fails + 1))
      [ "$fails" -ge 3 ] && exit 0
      sleep 5
      ;;
  esac
done
