#!/bin/sh
# Zen mode: centers the focused column and dims all the other windows.
#   zen.sh          turns it on (strength 0.5), or off again
#   zen.sh 0.3      turns it on with this strength (0 to 1), or changes the strength
# The global "center focused column" setting moves the windows of every display, and
# `align-column center` does not last: niri.keepStripEndsOnScreen pulls the first and
# the last column back. So settings.luau reads its per-display overrides from
# zen.luau. A display enters that list when it gets the focus, and stays until the end.
ctl=${OMNIWMCTL:-/opt/homebrew/bin/omniwmctl}
file=${ZEN_FILE:-$HOME/.config/omniwm/zen.luau}
dir=${TMPDIR:-/tmp}/omniwm-zen
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")

write() {
	printf 'return {%s}\n' "$1" >"$file.new" && mv "$file.new" "$file"
}

add_display() {
	row=$("$ctl" query displays | /usr/bin/jq -r '.result.payload.displays[] | select(.isCurrent and .uuid)
		| "{ id = \"\(.uuid)\", monitorName = \(.name | tojson), monitorDisplayUUID = \"\(.uuid)\", centerFocusedColumn = \"always\" },"')
	[ -n "$row" ] || return
	grep -qF "$row" "$file" 2>/dev/null && return
	write "$(sed -n 's/^return {\(.*\)}$/\1/p' "$file" 2>/dev/null) $row"
}

# The watcher calls this each time another display gets the focus.
if [ "$1" = --display ]; then
	cat >/dev/null
	[ -d "$dir" ] && add_display
	exit 0
fi

watcher() {
	pid=$(cat "$dir/pid" 2>/dev/null) && ps -o command= -p "$pid" | grep -q 'watch focused-monitor'
}

state=$("$ctl" query inactive-dimming) || exit 1
enabled=$(printf '%s' "$state" | /usr/bin/jq -r .result.payload.enabled)
strength=$(printf '%s' "$state" | /usr/bin/jq -r .result.payload.strength)

if [ "$enabled" = true ] && [ $# -eq 0 ]; then
	before=$(cat "$dir/strength" 2>/dev/null || echo 0.05)
	watcher && kill "$pid"
	rm -rf "$dir"
	write ""
	"$ctl" command set-inactive-dimming off
	"$ctl" command set-inactive-dimming strength "$before"
else
	mkdir -p "$dir"
	# The strength from before, which turning zen mode off puts back.
	[ "$enabled" = true ] || printf '%s\n' "$strength" >"$dir/strength"
	"$ctl" command set-inactive-dimming strength "${1:-0.5}"
	"$ctl" command set-inactive-dimming on
	add_display
	if ! watcher; then
		nohup "$ctl" watch focused-monitor --reconnect --exec "$self" --display </dev/null >/dev/null 2>&1 &
		echo $! >"$dir/pid"
	fi
fi
