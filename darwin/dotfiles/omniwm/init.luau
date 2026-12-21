-- OmniWM key bindings and window rules, mirroring linux/dotfiles/hypr/ as far
-- as macOS allows. OmniWM reloads this file when it is saved; settings.luau
-- beside it holds the plain settings and stays writable for the Settings UI.
--
-- Modifiers. Hyprland uses Super alone, but on macOS that key is Command, and
-- every Command + letter belongs to the applications. The left Option key is
-- free: the home-row Alt keys of the keyboard send left Option, and its accent
-- layer sends right Option, which these bindings leave alone.
--   main = Left Option             (SUPER in Hyprland)
--   move = Control + Left Option   (CONTROL + SUPER in Hyprland)

local wm = omniwm
local main = "Left Option+"
local move = "Control+Left Option+"

-- Global chords of other applications are set in those applications, not here:
-- Raycast owns Command + Space, the Leader Key and the clipboard history, and
-- Handy owns Left Option + Space. Keep the chords here clear of theirs.

-- PROGRAMS
-- Command + Q closes apps; Q opens the Overview instead (see OVERVIEW AND MENUS).
-- A new Ghostty window opens in the directory of the last focused terminal, as
-- Ghostty's new_window action does on Linux. Without a window, it opens in $HOME.
-- Only the new window is activated: activating the app would raise its last
-- window first, and OmniWM would follow that window to its workspace.
-- When Ghostty is not running, `open` starts it. `open` copies the caller's
-- environment into the new app: an empty one keeps a stale
-- __NIX_DARWIN_SET_ENVIRONMENT_DONE of OmniWM from leaving the shell without the
-- Nix profile in its PATH.
wm.keymap.set(
	main .. "Return",
	wm.act.launch({
		"/bin/sh",
		"-c",
		[[
if /usr/bin/pgrep -xq ghostty; then
	/usr/bin/osascript \
		-e 'tell application "Ghostty"' \
		-e 'set cfg to new surface configuration' \
		-e 'if (count of windows) > 0 then' \
		-e 'set dir to working directory of focused terminal of selected tab of front window' \
		-e 'if dir is not missing value and dir is not "" then set initial working directory of cfg to dir' \
		-e 'end if' \
		-e 'activate window (new window with configuration cfg)' \
		-e 'end tell'
else
	/usr/bin/env -i HOME="$HOME" USER="$(id -un)" /usr/bin/open -a Ghostty "$HOME"
fi
]],
	})
)

-- TILING AND WINDOW MOVEMENT
-- OSEN forms a directional diamond on the physical keyboard.
local directions: { [string]: "up" | "left" | "down" | "right" } = {
	O = "up",
	S = "left",
	E = "down",
	N = "right",
}

-- Focus across monitors. OmniWM's own crossing (focus.crossesMonitorAtEdge,
-- turned off in settings.luau) picks the window nearest on screen, which on the
-- portrait display above the staircase is always the bottom one. Focus Next and
-- Previous Monitor restore the window last focused there instead, so left and
-- right use them at the edge of the strip. The routing map puts every display on
-- one row, so up and down never cross, and the `monitors` read lists the displays
-- from left to right.
local function monitorToward(ctx: ConfigContext, direction: string): ("next" | "prev")?
	local monitors = ctx.monitors
	if not monitors then
		return nil
	end
	for index, monitor in monitors do
		if monitor.current then
			if direction == "left" and index > 1 then
				return "prev"
			elseif direction == "right" and index < #monitors then
				return "next"
			end
			return nil
		end
	end
	return nil
end

-- Whether focus would leave the strip: true or false, or nil for a window
-- outside a Niri strip, which keeps OmniWM's own focus.
local function atStripEdge(ctx: ConfigContext, direction: string): boolean?
	if not ctx.windowId then
		return true
	end
	local placement = ctx.placement
	if not placement or not placement.column then
		return nil
	end
	if not placement.vertical then
		if direction == "left" then
			return placement.column == 1
		end
		return placement.column == placement.columns
	end
	-- A portrait strip stacks rows: left and right stay inside the focused row,
	-- so compare the frames of its windows.
	local frames = {}
	for _, window in ctx.workspaceWindows or {} do
		frames[window.id] = window.frame
	end
	local own = frames[ctx.windowId]
	if not own then
		return nil
	end
	for _, id in placement.members do
		local frame = frames[id]
		if id ~= ctx.windowId and frame then
			if direction == "left" and frame.x < own.x then
				return false
			elseif direction == "right" and frame.x > own.x then
				return false
			end
		end
	end
	return true
end

-- OmniWM's own directional focus, sent through omniwmctl. A callback that
-- dispatches wm.cmd.focus is checked against the focused window of its
-- snapshot, and OmniWM rejects it as staleWindowId when focus has moved since
-- then, which happens right after a monitor switch. The script cannot see that
-- rejection. omniwmctl acts on the current state and reports its result, so a
-- failure is retried once and only shown when the retry fails too.
local function focusNative(direction: string, retried: boolean?)
	wm.launch({ "/opt/homebrew/bin/omniwmctl", "command", "focus", direction }, function(result: ConfigLaunchResult)
		if result.status == "exited" and result.code == 0 then
			return
		end
		if not retried then
			focusNative(direction, true)
			return
		end
		-- omniwmctl prints "error: <code>" on standard output.
		local output = (result.stdout .. result.stderr):gsub("^%s+", ""):gsub("%s+$", "")
		local detail = if output ~= "" then output else result.error or result.status
		wm.notify("Focus " .. direction .. " failed: " .. detail)
	end)
end

for key, direction in directions do
	if direction == "left" or direction == "right" then
		wm.keymap.set(main .. key, function(ctx: ConfigContext)
			local monitor = monitorToward(ctx, direction)
			if monitor == "next" and atStripEdge(ctx, direction) then
				wm.dispatch(wm.cmd.focusMonitor("next"))
			elseif monitor == "prev" and atStripEdge(ctx, direction) then
				wm.dispatch(wm.cmd.focusMonitor("prev"))
			else
				focusNative(direction)
			end
		end, {
			reads = { "placement", "workspaceWindows", "monitors", "frames", "details" },
			label = "Focus " .. direction,
		})
	else
		wm.keymap.set(main .. key, wm.cmd.focus(direction))
	end
	wm.keymap.set(move .. key, wm.cmd.move(direction))
end

wm.keymap.set(main .. "A", wm.cmd.focusMonitor("next"))

-- Resize mode: main + R, then OSEN; Escape or Return goes back to normal.
-- Chords inside a mode cannot name a side, so they are bare keys.
local resize = wm.keymap.mode("resize")
wm.keymap.set(main .. "R", resize)
wm.keymap.set("O", wm.cmd.setWindowSecondarySpan("-5%"), { mode = "resize", repeatWhileHeld = true })
wm.keymap.set("E", wm.cmd.setWindowSecondarySpan("+5%"), { mode = "resize", repeatWhileHeld = true })
wm.keymap.set("S", wm.cmd.setContainerPrimarySpan("-5%"), { mode = "resize", repeatWhileHeld = true })
wm.keymap.set("N", wm.cmd.setContainerPrimarySpan("+5%"), { mode = "resize", repeatWhileHeld = true })
wm.keymap.set("Return", wm.cmd.exitKeyboardMode(), { mode = "resize" })

wm.on("keybinds.submap", function(event: ConfigSubmapEvent)
	if event.name == "resize" then
		wm.notify("RESIZE: O/E height | S/N width | Esc/Enter to exit")
	end
end)

-- SIZES AND TABS
-- Every window-management key sits on the left hand; the modifiers are held on
-- I (Option) and T (Control) with the right hand. A tabbed column stands in for
-- a Hyprland group: O and E switch its tabs, as they move focus in a stack.
-- C steps through the width presets in settings.luau, full width included.
wm.keymap.set(main .. "C", wm.cmd.cycleSize("forward"))
wm.keymap.set(move .. "C", wm.cmd.cycleSize("backward"))
wm.keymap.set(move .. "P", wm.cmd.balanceSizes())
wm.keymap.set(main .. "Minus", wm.cmd.toggleColumnTabbed())

-- WINDOW STATE
wm.keymap.set(main .. "X", wm.cmd.toggleFocusedWindowFloating())

-- Always float this app: move + X adds an app rule that floats every window of
-- the focused app, now and in the future, or removes it when it exists. Only a
-- plain rule (bundle ID and Float, nothing narrower) counts as "this app's
-- rule"; rules made in the App Rules window with titles or roles stay alone.
-- Rules live in settings.luau, so they survive restarts. Option + Tab reaches
-- floating windows of the workspace.
local omniwmctl = "/opt/homebrew/bin/omniwmctl"

local function appFloatRule(ctx: ConfigContext, bundle: string): string?
	for _, rule in ctx.rules or {} do
		if
			rule.bundleId == bundle
			and rule.layout == "float"
			and not rule.appNameSubstring
			and not rule.titleSubstring
			and not rule.titleRegex
			and not rule.axRole
			and not rule.axSubrole
			and not rule.assignToWorkspace
			and not rule.scratchpad
		then
			return rule.id
		end
	end
	return nil
end

wm.keymap.set(move .. "X", function(ctx: ConfigContext)
	local bundle = ctx.bundleId
	if not bundle or bundle == "" then
		wm.notify("This window has no app ID to make a rule from")
		return
	end
	local existing = appFloatRule(ctx, bundle)
	local argv = if existing
		then { omniwmctl, "rule", "remove", existing }
		else { omniwmctl, "rule", "add", "--bundle-id", bundle, "--layout", "float" }
	wm.launch(argv, function(result: ConfigLaunchResult)
		if result.status ~= "exited" or result.code ~= 0 then
			wm.notify("The rule change failed: " .. (result.error or result.stderr))
			return
		end
		-- Re-evaluate the focused window, so that it floats or tiles right away.
		wm.launch({ omniwmctl, "rule", "apply", "--focused" })
		wm.notify(if existing then "New windows of this app tile again" else "Windows of this app now float")
	end)
end, { reads = { "rules" }, label = "Always float this app" })
wm.keymap.set(main .. "V", wm.cmd.toggleFullscreen())

-- OVERVIEW AND MENUS
-- Control + Up is Mission Control's chord; configuration.nix turns that off.
wm.keymap.set("Control+Up Arrow", wm.cmd.toggleOverview())
wm.keymap.set(main .. "Q", wm.cmd.toggleOverview())
-- Searches the menu items of the focused app, like Help > Search.
wm.keymap.set(main .. "M", wm.cmd.openCommandPalette("menu"))
-- Comma is the Settings key of macOS (Command + Comma); this one opens OmniWM's.
wm.keymap.set(move .. "Comma", wm.cmd.openSettings())
-- WORKSPACES

-- Ten workspaces per display, as the decades of hypr/workspaces.lua. The bar
-- shows 0-9 on the main display and 10-19 on the portrait one. Workspace IDs
-- must be positive, so the main display's 0 is workspace 20, shown as "0" in
-- settings.luau. A digit goes to that workspace on the display in use.
local function workspaceFor(ctx: ConfigContext, digit: number): number
	for _, monitor in ctx.monitors or {} do
		if monitor.current and not monitor.main then
			return 10 + digit
		end
	end
	return if digit == 0 then 20 else digit
end

for digit = 0, 9 do
	local key = tostring(digit)
	wm.keymap.set(main .. key, function(ctx: ConfigContext)
		wm.dispatch(wm.cmd.switchWorkspace(workspaceFor(ctx, digit)))
	end, { reads = { "monitors", "details" }, label = "Switch to workspace " .. key })
	wm.keymap.set(move .. key, function(ctx: ConfigContext)
		wm.dispatch(wm.cmd.moveToWorkspace(workspaceFor(ctx, digit)))
	end, { reads = { "monitors", "details" }, label = "Move window to workspace " .. key })
end

-- W/F occupy the Page Up/Page Down positions of the Nav layer. They step through
-- the ten workspaces of the display in use and wrap around, empty ones
-- included, as navigate_workspace in hypr/workspaces.lua. OmniWM's own
-- Next/Previous Workspace skip the empty workspaces that the bar hides.
local function decadeOf(raw: number): { number }
	if raw >= 10 and raw <= 19 then
		return { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }
	end
	return { 20, 1, 2, 3, 4, 5, 6, 7, 8, 9 }
end

local function stepFrom(ctx: ConfigContext, delta: number): number?
	local raw = tonumber(ctx.workspace)
	if not raw then
		return nil
	end
	-- Workspace 20 is labelled "0" in the bar.
	if raw == 0 then
		raw = 20
	end
	local decade = decadeOf(raw)
	for index, number in decade do
		if number == raw then
			return decade[(index - 1 + delta) % #decade + 1]
		end
	end
	return nil
end

local steps: { [string]: number } = { W = -1, F = 1 }
for key, delta in steps do
	wm.keymap.set(main .. key, function(ctx: ConfigContext)
		local target = stepFrom(ctx, delta)
		if target then
			wm.dispatch(wm.cmd.switchWorkspace(target))
		end
	end, { label = if delta < 0 then "Previous workspace" else "Next workspace" })
	wm.keymap.set(move .. key, function(ctx: ConfigContext)
		local target = stepFrom(ctx, delta)
		if target then
			wm.dispatch(wm.cmd.moveToWorkspace(target))
		end
	end, { label = if delta < 0 then "Move window to previous workspace" else "Move window to next workspace" })
end
