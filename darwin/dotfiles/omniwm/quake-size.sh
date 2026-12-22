#!/bin/sh
# Sets the size of the Quake terminal: quake-size.sh <width %> <height %>.
# settings.luau reads quake.luau, and OmniWM loads both again when it changes.
file=$HOME/.config/omniwm/quake.luau
new="return { width = $1, height = $2 }"
[ "$(cat "$file" 2>/dev/null)" = "$new" ] && exit 0
printf '%s\n' "$new" >"$file.new" && mv "$file.new" "$file"
# OmniWM needs about 50 ms to load it, before init.luau opens the terminal.
sleep 0.1
