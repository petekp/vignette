#!/bin/sh
# Delivers the requests Vignette sends to this Claude Code session. Claude Code runs this monitor for
# the whole session, and each line it prints reaches Claude as a notification. Claude acts on one
# that starts a turn but treats one arriving mid-turn as background output, so a request waits while
# a turn runs. The inbox is named by the Claude Code process, since /clear gives the process a new
# session id and this monitor keeps running.
root=$(cat "$(dirname "$0")/inbox-root" 2>/dev/null)
[ -n "$root" ] && [ -n "$CLAUDE_PID" ] || exit 0
box="$root/$CLAUDE_PID"
mkdir -p "$box" 2>/dev/null && chmod 700 "$box" || exit 0

# One monitor per session. A plugin reload can start a second one, which would print each request twice.
# A hung monitor keeps its process but stops touching `alive`, so the next one takes the inbox over.
owner=$(cat "$box/monitor" 2>/dev/null)
owner_is_working() {
    [ -n "$owner" ] && [ "$owner" != "$$" ] && kill -0 "$owner" 2>/dev/null &&
        [ -n "$(/usr/bin/find "$box/alive" -mtime -30s 2>/dev/null)" ]
}
if owner_is_working; then exit 0; fi
echo $$ > "$box/monitor"

# Whether another monitor took the inbox over while this one hung. An empty file is one being written.
taken_over() {
    current=
    read -r current 2>/dev/null < "$box/monitor"
    [ -n "$current" ] && [ "$current" != "$$" ]
}

[ -n "$CLAUDE_CODE_SESSION_ID" ] && printf '%s\n' "$CLAUDE_CODE_SESSION_ID" > "$box/session"
[ -f "$box/turn" ] || echo idle > "$box/turn"
pwd -P > "$box/cwd"

# Stop does not run when the person interrupts a turn, so `turn` still says busy. The transcript's
# last entry is then Claude Code's interrupt marker.
between_turns() {
    turn=
    read -r turn 2>/dev/null < "$box/turn"
    [ "$turn" != busy ] && return 0
    transcript=$(cat "$box/transcript" 2>/dev/null)
    [ -n "$transcript" ] && tail -n 1 "$transcript" 2>/dev/null | grep -q '\[Request interrupted by user'
}

has_request() {
    for request in "$box"/*.line; do
        [ -f "$request" ] && return 0
    done
    return 1
}

# Every open session runs this loop all day, so a look at an empty inbox starts no process but the sleep.
ticks=0
while kill -0 "$CLAUDE_PID" 2>/dev/null; do
    if taken_over; then exit 0; fi
    if has_request && between_turns; then
        # Vignette names each file by the time it was written, so the glob's order is the order sent.
        for request in "$box"/*.line; do
            [ -f "$request" ] || continue
            cat "$request" && rm -f "$request"
        done
    fi
    [ $((ticks % 10)) -eq 0 ] && echo > "$box/alive"
    ticks=$((ticks + 1))
    sleep 0.3
done
# The folder stays when Claude Code stops this monitor first. Vignette removes an inbox whose process has exited.
rm -rf "$box"
