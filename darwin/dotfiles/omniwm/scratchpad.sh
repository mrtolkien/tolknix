#!/bin/sh
# Shows or hides the scratchpad of one app: scratchpad.sh <slot> <bundle ID>.
# init.luau (Option + M, D, T) and the Leader Key both call it.
#
# A window of the app that was taken out of the scratchpad goes back in first.
# Without any window, the app opens one, and the rule in init.luau adds it to the
# slot, which OmniWM shows when the new window has the focus.
slot=$1
bundle=$2
ctl=/opt/homebrew/bin/omniwmctl

windows=$("$ctl" query windows --bundle-id "$bundle" --format json) || exit 1
count=$(printf '%s' "$windows" | /usr/bin/jq '[.result.payload.windows[] | select(.isScratchpad == true)] | length')

if [ "$count" -eq 0 ]; then
	loose=$(printf '%s' "$windows" | /usr/bin/jq -r '[.result.payload.windows[]] | sort_by(.focusRank // 9999) | .[0].id // empty')
	if [ -z "$loose" ]; then
		exec /usr/bin/open -b "$bundle"
	fi
	"$ctl" window assign-to-scratchpad "$loose" "$slot" >/dev/null || exit 1
fi
exec "$ctl" command scratchpad toggle "$slot" >/dev/null
