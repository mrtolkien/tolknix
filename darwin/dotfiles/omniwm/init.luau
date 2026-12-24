-- OmniWM key bindings and window rules. OmniWM reloads this file when it is
-- saved; settings.luau beside it holds the plain settings and stays writable for
-- the Settings UI.
--
-- Modifiers. Hyprland uses Super alone, but on macOS that key is Command, and
-- every Command + letter belongs to the applications. The window key of the
-- keyboard (hold E or T) holds Control + Option, and the index finger adds
-- Command.
--   main = Control + Option             (SUPER in Hyprland)
--   move = Control + Option + Command   (CONTROL + SUPER in Hyprland)
-- Do not name a side, as in "Left Option": macOS hides those chords from OmniWM
-- while an app has Secure Input on. Do not use Option + Shift + Command either:
-- with Q, it logs out at once when OmniWM is not running. All four modifiers
-- together start the diagnostics of macOS on some keys.
--
-- The left hand holds the window keys, the right hand the things to summon.
-- keymap.json beside this file is the drawing that main + J shows: change the
-- two together.

local wm = omniwm
local main = "Control+Option+"
local move = "Control+Option+Command+"
local omniwmctl = "/opt/homebrew/bin/omniwmctl"
-- darwin/omniwm-companion: the terminal border, the pointer and the keymap drawing.
local companion = "/Users/tolki/.config/omniwm/companion"

-- Global chords of other applications are set in those applications, not here:
-- Raycast owns Command + Space, the Leader Key and the clipboard history, and
-- Handy owns Left Option + Space. Keep the chords here clear of theirs.

local function windowRow(rows: { read [number]: ConfigWindowRow }?, id: string?): ConfigWindowRow?
	for _, row in rows or {} do
		if row.id == id then
			return row
		end
	end
	return nil
end

-- PROGRAMS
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

-- Q closes the window, with all its tabs; move + Q quits the app. The companion
-- asks the app to quit as Command + Q does, so unsaved work still gets a dialog.
wm.keymap.set(main .. "Q", wm.cmd.closeFocusedWindow())
wm.keymap.set(move .. "Q", function(ctx: ConfigContext)
	local row = windowRow(ctx.workspaceWindows, ctx.windowId)
	if row and row.pid and row.bundleId ~= "com.apple.finder" then
		wm.launch({ companion, "quit", tostring(row.pid) })
	end
end, { reads = { "workspaceWindows", "details" }, label = "Quit app" })

-- FOCUS AND MOVEMENT
-- OSEN forms a directional diamond on the physical keyboard. Focus and moves
-- stop at the edge of the display (both crossings are off in settings.luau).
local directions: { [string]: "up" | "left" | "down" | "right" } = {
	O = "up",
	S = "left",
	E = "down",
	N = "right",
}
for key, direction in directions do
	wm.keymap.set(main .. key, wm.cmd.focus(direction))
	wm.keymap.set(move .. key, wm.cmd.move(direction))
end

-- Moves focus only: between the floating windows, a shown scratchpad included,
-- and the tiled ones.
wm.keymap.set(main .. "A", wm.cmd.toggleFloatingFocus())

-- P is the only way to the other display, which gets back the window last
-- focused there.
wm.keymap.set(main .. "P", wm.cmd.focusMonitor("next"))

-- move + P sends the window there, into the workspace on screen: on the right of
-- the others, or below them on the vertical display, whose strip starts at the
-- bottom. The focus goes with it.
wm.keymap.set(move .. "P", function(ctx: ConfigContext)
	local row = windowRow(ctx.workspaceWindows, ctx.windowId)
	if not row then
		return
	end
	if row.scratchpadSlot then
		wm.notify("Open this scratchpad on the other display with its own key")
		return
	end
	for _, monitor in ctx.monitors or {} do
		if monitor.id ~= row.monitor then
			local destination: ConfigWindowDestination = if monitor.orientation == "vertical"
				then { display = monitor.id, column = 1 }
				else { display = monitor.id }
			wm.dispatch("window", "move-to-workspace", row.id, destination)
			wm.dispatch("window", "focus", row.id)
			return
		end
	end
end, { reads = { "workspaceWindows", "monitors", "details" }, label = "Move window to the other display" })

-- main + L lends the window to the other display: it fills an empty workspace
-- there, so neither display's workspaces change. The same chord brings it back
-- to its place, and the other display shows its earlier workspace again. A loan
-- is forgotten when this file reloads.
-- move-to-workspace takes the name of a workspace, and refuses its ID.
type Loan = { home: string, column: number?, span: number?, away: string, shown: string? }
local loans: { [string]: Loan? } = {}

local function lend(ctx: ConfigContext, row: ConfigWindowRow)
	local there: string? = nil
	for _, monitor in ctx.monitors or {} do
		if monitor.id ~= row.monitor then
			there = monitor.id
		end
	end
	local home: string? = nil
	local shown: string? = nil
	local target: ConfigWorkspaceRow? = nil
	for _, workspace in ctx.workspaces or {} do
		if workspace.name == row.workspace or workspace.id == row.workspace then
			home = workspace.name
		end
		if there and workspace.monitor == there then
			if workspace.visible then
				shown = workspace.name
			end
			-- The highest empty number, away from the ones in daily use. 20 is
			-- the main display's "0".
			local counts = workspace.windowCounts
			local number = workspace.number or 0
			if counts and counts.total == 0 and number ~= 20 then
				if not target or number > (target.number or 0) then
					target = workspace
				end
			end
		end
	end
	if not there or not home then
		wm.notify("There is no other display to lend this window to")
		return
	end
	if not target then
		wm.notify("The other display has no empty workspace")
		return
	end
	loans[row.id] = { home = home, column = row.column, span = row.columnSpan, away = target.name, shown = shown }
	wm.dispatch("window", "move-to-workspace", row.id, target.name)
	if row.column then
		wm.dispatch("window", "set-container-primary-span", row.id, "100%")
	end
	wm.dispatch("window", "focus", row.id)
end

local function bringBack(row: ConfigWindowRow, loan: Loan)
	loans[row.id] = nil
	wm.dispatch("window", "move-to-workspace", row.id, loan.home)
	if loan.column then
		if loan.span then
			wm.dispatch("window", "set-container-primary-span", row.id, string.format("%.3f%%", loan.span * 100))
		end
		wm.dispatch("window", "move-column-to-index", row.id, loan.column)
	end
	if loan.shown and loan.shown ~= loan.away then
		wm.dispatch("workspace", "focus-name", loan.shown)
	end
	wm.dispatch("window", "focus", row.id)
end

wm.keymap.set(main .. "L", function(ctx: ConfigContext)
	local row = windowRow(ctx.workspaceWindows, ctx.windowId)
	if not row then
		return
	end
	if row.scratchpadSlot then
		wm.notify("Take this window out of its scratchpad first, with ⌃⌥X")
		return
	end
	local loan = loans[row.id]
	local here: string? = nil
	for _, workspace in ctx.workspaces or {} do
		if workspace.name == row.workspace or workspace.id == row.workspace then
			here = workspace.name
		end
	end
	if loan and loan.away == here then
		bringBack(row, loan)
	else
		lend(ctx, row)
	end
end, {
	reads = { "workspaceWindows", "workspaces", "monitors", "columns", "details" },
	label = "Lend window to the other display, or bring it back",
})

wm.on("window.close", function(event: ConfigWindowEdge)
	loans[event.id] = nil
end)

-- SIZES
-- Resizing or opening a window leaves the others alone (niri.shrinkToFit is off).
-- The presets in settings.luau are a third, a half and two thirds.
wm.keymap.set(main .. "C", wm.cmd.cycleSize("forward"))
wm.keymap.set(move .. "C", wm.cmd.cycleSize("backward"))
wm.keymap.set(main .. "B", wm.cmd.toggleContainerFullPrimarySpan())
wm.keymap.set(move .. "B", wm.cmd.balanceSizes())

-- main + Z fits the other visible columns into the space that the focused one
-- leaves. It keeps its size, and they share the rest in proportion to theirs.
-- OmniWM sizes a column as a share of the display plus one gap, and each column
-- takes one gap, so the shares of a full display add up to 1.
wm.keymap.set(main .. "Z", function(ctx: ConfigContext)
	local own = windowRow(ctx.workspaceWindows, ctx.windowId)
	if not own or not own.column or not own.frame then
		return
	end
	local columns: { read [number]: ConfigWorkspaceColumn }? = nil
	for _, workspace in ctx.workspaces or {} do
		if workspace.name == own.workspace then
			columns = workspace.columns
		end
	end
	local rest: number? = nil
	for _, monitor in ctx.monitors or {} do
		local area = monitor.workingFrame
		if monitor.id == own.monitor and area then
			local vertical = monitor.orientation == "vertical"
			local gap = monitor.innerGap or 0
			local size = if vertical then own.frame.height else own.frame.width
			rest = 1 - (size + gap) / ((if vertical then area.height else area.width) + gap)
		end
	end
	if not columns or not rest then
		return
	end
	-- One window stands for its column.
	local others: { [number]: ConfigWindowRow } = {}
	local total = 0
	for _, row in ctx.workspaceWindows or {} do
		local column = row.column
		if column and column ~= own.column and not others[column] and row.columnSpan then
			local seen = columns[column]
			if seen and seen.viewport == "intersecting" then
				others[column] = row
				total += row.columnSpan
			end
		end
	end
	if total == 0 then
		return
	end
	if rest < 0.1 then
		wm.notify("This window leaves no room for the others")
		return
	end
	for _, row in others do
		local share = rest * (row.columnSpan or 0) / total
		wm.dispatch("window", "set-container-primary-span", row.id, string.format("%.3f%%", share * 100))
	end
end, {
	reads = { "workspaceWindows", "workspaces", "monitors", "columns", "frames", "details" },
	label = "Fit the other visible windows",
})

-- Fine resize mode: move + Z, then OSEN; Escape or Return goes back to normal.
-- Chords inside a mode cannot name a side, so they are bare keys.
wm.keymap.set(move .. "Z", wm.keymap.mode("resize"))
wm.keymap.set("O", wm.cmd.setWindowSecondarySpan("-5%"), { mode = "resize", repeatWhileHeld = true, label = "Shorter" })
wm.keymap.set("E", wm.cmd.setWindowSecondarySpan("+5%"), { mode = "resize", repeatWhileHeld = true, label = "Taller" })
wm.keymap.set(
	"S",
	wm.cmd.setContainerPrimarySpan("-5%"),
	{ mode = "resize", repeatWhileHeld = true, label = "Narrower" }
)
wm.keymap.set("N", wm.cmd.setContainerPrimarySpan("+5%"), { mode = "resize", repeatWhileHeld = true, label = "Wider" })
wm.keymap.set("Return", wm.cmd.exitKeyboardMode(), { mode = "resize", label = "Done" })

-- STACKS AND TABS
-- A new window opens in a column of its own, to the right of the focused one, or
-- below it on the vertical display.
-- It then joins that column in two cases: the column is tabbed, or main + V was
-- pressed before. The mode of main + V only turns the border green and shows its
-- name: F20 is a key that no keyboard here sends, since a mode needs one.
local below = wm.keymap.mode("below")
wm.keymap.set("F20", wm.cmd.exitKeyboardMode(), { mode = "below", label = "The next window opens below" })
local mode = "normal"
wm.on("keybinds.submap", function(event: ConfigSubmapEvent)
	mode = event.name
end)
wm.keymap.set(main .. "V", function()
	wm.dispatch(if mode == "below" then wm.cmd.exitKeyboardMode() else below)
end, { label = "The next window opens below" })

-- Joins the column on the left, or leaves the shared one. The first column has
-- nothing on its left, so it joins the one on its right.
wm.keymap.set(move .. "V", function(ctx: ConfigContext)
	local row = windowRow(ctx.workspaceWindows, ctx.windowId)
	if row and row.column == 1 and row.columnSize == 1 then
		wm.dispatch(wm.cmd.consumeOrExpelWindowRight())
	else
		wm.dispatch(wm.cmd.consumeOrExpelWindowLeft())
	end
end, { reads = { "workspaceWindows", "columns", "details" }, label = "Stack or unstack" })

wm.keymap.set(main .. "Minus", wm.cmd.toggleColumnTabbed())

-- New windows wait here until the layout has given them a column. To join the
-- column on the left, a window must also have the focus: OmniWM's command acts on
-- the focused window, and nothing else.
local arriving: { [string]: { stack: boolean, since: number } } = {}
-- OmniWM also reports the windows that are already open when it starts: those
-- keep their place.
local loaded = os.time()

local function settle(event: ConfigLookups)
	if next(arriving) == nil then
		return
	end
	for id, arrival in arriving do
		if os.time() - arrival.since > 3 then
			arriving[id] = nil
			continue
		end
		local row = windowRow(event.windows, id)
		local column = row and row.column
		if not row or not column then
			continue
		end
		if column < 2 or row.columnSize ~= 1 then
			arriving[id] = nil
			continue
		end
		local tabbed = false
		local vertical = false
		local focused = false
		for _, monitor in event.monitors or {} do
			if monitor.id == row.monitor then
				vertical = monitor.orientation == "vertical"
			end
		end
		for _, workspace in event.workspaces or {} do
			if workspace.name == row.workspace or workspace.id == row.workspace then
				local left = workspace.columns and workspace.columns[column - 1]
				tabbed = left ~= nil and left.mode == "tabbed"
				focused = workspace.focused == true and workspace.focusedWindow == id
			end
		end
		if tabbed or arrival.stack then
			if focused then
				arriving[id] = nil
				wm.dispatch(wm.cmd.consumeOrExpelWindowLeft())
				return
			end
			continue
		end
		arriving[id] = nil
		if vertical then
			-- A vertical strip runs from the bottom up, so the new window opens
			-- above the focused one: swap them.
			wm.dispatch("window", "move-column", id, "down")
		end
	end
end

-- FLOATING WINDOWS
-- X floats a tiled window. A floating window, or one in any scratchpad, goes
-- back to tiling in the workspace on screen. Assigning a window to the slot it
-- is in takes it out of there.
wm.keymap.set(main .. "X", function(ctx: ConfigContext)
	local row = windowRow(ctx.workspaceWindows, ctx.windowId)
	if row and row.scratchpadSlot then
		wm.dispatch("window", "assign-to-scratchpad", row.id, row.scratchpadSlot)
	else
		wm.dispatch(wm.cmd.toggleFocusedWindowFloating())
	end
end, { reads = { "workspaceWindows", "details" }, label = "Float, or back to tiling" })

-- Always float this app: move + X adds an app rule that floats every window of
-- the focused app, now and in the future, or removes it when it exists. Only a
-- plain rule (bundle ID and Float, nothing narrower) counts as "this app's
-- rule"; rules made in the App Rules window with titles or roles stay alone.
-- Rules live in settings.luau, so they survive restarts. Option + Tab reaches
-- floating windows of the workspace.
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
-- A floating window that opens away from the window in use, such as the Finder's
-- Get Info, moves to the centre of that window.
local function centreOverLast(event: ConfigWindowEdge, row: ConfigWindowRow)
	local frame = row.frame
	if not frame or (row.title and string.find(row.title, "Picture%-in%-Picture")) then
		return
	end
	local last: ConfigWindowRow? = nil
	for _, other in event.windows or {} do
		if other.id ~= row.id and other.visible and other.frame and other.focusRank then
			if not last or other.focusRank < (last.focusRank or math.huge) then
				last = other
			end
		end
	end
	local under = last and last.frame
	if not under then
		return
	end
	local x, y = frame.x + frame.width / 2, frame.y + frame.height / 2
	if x >= under.x and x <= under.x + under.width and y >= under.y and y <= under.y + under.height then
		return
	end
	local centred: ConfigFloatingFrame = {
		x = under.x + (under.width - frame.width) / 2,
		y = under.y + (under.height - frame.height) / 2,
	}
	wm.dispatch("window", "set-floating-frame", row.id, centred)
end

-- The side of the square that the Quake terminal and the pads share: 95 % of the
-- shorter side of the display, the same length on both of them.
local function quakeSide(frame: ConfigRect): number
	return 0.95 * math.min(frame.width, frame.height)
end

local function squareOn(ctx: ConfigLookups, monitorId: string?): ConfigFloatingFrame?
	for _, monitor in ctx.monitors or {} do
		local frame = monitor.visibleFrame
		if monitor.id == monitorId and frame then
			local side = quakeSide(frame)
			return {
				x = frame.x + (frame.width - side) / 2,
				y = frame.y + (frame.height - side) / 2,
				width = side,
				height = side,
			}
		end
	end
	return nil
end

-- The browser scratchpad is a Firefox window of its own. main + I opens it, and
-- the next new Firefox window goes into the slot, so no rule is needed and the
-- other windows of Firefox stay where they are.
local browserSlot = 7
local browserAsked = 0

local function takeBrowser(event: ConfigWindowEdge, row: ConfigWindowRow): boolean
	if row.bundleId ~= "org.mozilla.firefox" or os.time() - browserAsked > 8 then
		return false
	end
	browserAsked = 0
	wm.dispatch("window", "assign-to-scratchpad", row.id, browserSlot)
	local square = squareOn(event, row.monitor)
	if square then
		wm.dispatch("window", "set-floating-frame", row.id, square)
	end
	wm.dispatch(wm.cmd.scratchpad("toggle", browserSlot))
	return true
end

-- The scratchpads of single apps open in the middle of the display. The Finder
-- gets the square of the Quake terminal: its Get Info windows, which are narrow,
-- and its further windows keep their size. Music and Todoist only become smaller
-- when they come from a full-height tile. This happens once per window and
-- display, so a window that is moved by hand stays there.
local centred: { [string]: boolean } = {}
local function centrePad(event: ConfigLookups, id: string?): boolean
	local row = windowRow(event.windows, id)
	local frame = row and row.frame
	local slot = row and row.scratchpadSlot
	if not row or not frame or not slot or slot > 3 then
		return false
	end
	if slot == 2 then
		if frame.width < 450 then
			return false
		end
		for _, other in event.windows or {} do
			if other.scratchpadSlot == 2 and other.id ~= row.id then
				return false
			end
		end
	end
	local key = row.id .. " " .. (row.monitor or "")
	for _, monitor in event.monitors or {} do
		local area = monitor.visibleFrame
		if monitor.id == row.monitor and area and not centred[key] then
			centred[key] = true
			local wide = monitor.orientation ~= "vertical"
			local width = math.min(frame.width, area.width * (if wide then 0.6 else 0.9))
			local height = math.min(frame.height, area.height * (if wide then 0.8 else 0.5))
			if slot == 2 then
				width, height = quakeSide(area), quakeSide(area)
			end
			local middle: ConfigFloatingFrame = {
				x = area.x + (area.width - width) / 2,
				y = area.y + (area.height - height) / 2,
				width = width,
				height = height,
			}
			wm.dispatch("window", "set-floating-frame", row.id, middle)
			return true
		end
	end
	return false
end

wm.on("window.open", function(event: ConfigWindowEdge)
	local row = windowRow(event.windows, event.id)
	if row and takeBrowser(event, row) then
		return
	end
	if row and row.floating then
		if not centrePad(event, event.id) then
			centreOverLast(event, row)
		end
		return
	end
	if os.time() - loaded < 10 then
		return
	end
	arriving[event.id] = { stack = mode == "below", since = os.time() }
	if mode == "below" then
		wm.dispatch(wm.cmd.exitKeyboardMode())
	end
	settle(event)
end, { reads = { "windows", "workspaces", "monitors", "columns", "frames", "details" } })

-- The bar marks a tabbed column in its own colour, even with a single window:
-- the workspace-windows widget reads this variable.
local function markTabs(event: ConfigLookups)
	local tabbed = false
	for _, workspace in event.workspaces or {} do
		if workspace.focused then
			local row = windowRow(event.windows, workspace.focusedWindow)
			local column = row and row.column
			local own = column and workspace.columns and workspace.columns[column]
			tabbed = own ~= nil and own.mode == "tabbed"
		end
	end
	local value: string = if tabbed then "1" else "0"
	wm.dispatch("shell", "set", "tabbed", value)
end

local layoutReads: { reads: { ConfigRead } } = { reads = { "windows", "workspaces", "monitors", "columns", "details" } }
wm.on("layout.changed", function(event: ConfigLookups)
	settle(event)
	markTabs(event)
end, layoutReads)
wm.on("window.active", function(event: ConfigWindowEvent)
	settle(event)
	markTabs(event)
	centrePad(event, event.id)
end, { reads = { "windows", "workspaces", "monitors", "columns", "frames", "details" } })

-- SCRATCHPADS
-- Slots 1 to 3 belong to one app each, whose windows join by rule; 4 to 6 take
-- any window; 7 holds one Firefox window. scratchpads.labels in settings.luau holds the letters shown in the bar. The
-- Leader Key opens the first three too, through scratchpad.sh.
local appPads: { { key: string, slot: number, bundle: string } } = {
	{ key = "M", slot = 1, bundle = "com.apple.Music" },
	{ key = "D", slot = 2, bundle = "com.apple.finder" },
	{ key = "T", slot = 3, bundle = "com.todoist.mac.Todoist" },
}
for _, pad in appPads do
	wm.rule({ bundleId = pad.bundle, scratchpad = pad.slot })
	wm.keymap.set(
		main .. pad.key,
		wm.act.launch({ "/bin/sh", "/Users/tolki/.config/omniwm/scratchpad.sh", tostring(pad.slot), pad.bundle })
	)
end

for key, slot in { H = 4, G = 5, Comma = 6 } :: { [string]: number } do
	wm.keymap.set(main .. key, function(ctx: ConfigContext)
		for _, row in ctx.windows or {} do
			if row.scratchpadSlot == slot then
				wm.dispatch(wm.cmd.scratchpad("toggle", slot))
				return
			end
		end
		wm.notify("Pad " .. (slot - 3) .. " is empty")
	end, { reads = { "windows", "details" }, label = "Pad " .. (slot - 3) })
	-- Only sends: assigning again would take the window out, which is X's job. The
	-- first window of an empty pad becomes the same centred square as the Quake
	-- terminal. The size is set once the window is hidden, so it opens that way.
	wm.keymap.set(move .. key, function(ctx: ConfigContext)
		local row = windowRow(ctx.workspaceWindows, ctx.windowId)
		if not row or row.scratchpadSlot == slot then
			return
		end
		wm.dispatch("window", "assign-to-scratchpad", row.id, slot)
		for _, other in ctx.windows or {} do
			if other.scratchpadSlot == slot then
				return
			end
		end
		local square = squareOn(ctx, row.monitor)
		if square then
			wm.dispatch("window", "set-floating-frame", row.id, square)
		end
	end, {
		reads = { "workspaceWindows", "windows", "monitors", "frames", "details" },
		label = "Send to pad " .. (slot - 3),
	})
end

wm.keymap.set(main .. "I", function(ctx: ConfigContext)
	for _, row in ctx.windows or {} do
		if row.scratchpadSlot == browserSlot then
			wm.dispatch(wm.cmd.scratchpad("toggle", browserSlot))
			return
		end
	end
	browserAsked = os.time()
	-- A running Firefox opens the window itself when its program is called again.
	wm.launch({
		"/bin/sh",
		"-c",
		[[
if /usr/bin/pgrep -xq firefox; then
	exec /Applications/Firefox.app/Contents/MacOS/firefox --new-window about:home
fi
exec /usr/bin/open -b org.mozilla.firefox
]],
	})
end, { reads = { "windows", "details" }, label = "Browser scratchpad" })

-- The Quake terminal is the same square on both displays, and shows at once. OmniWM has one pair of percentages for all displays,
-- so quake-size.sh changes the pair ahead of time, when the focus has been on
-- another display for a second. A quicker press of R waits for that change.
local quakeOn: string? = nil
local function sizeQuake(lookups: ConfigLookups, done: (() -> ())?): boolean
	for _, monitor in lookups.monitors or {} do
		local frame = monitor.visibleFrame
		if monitor.current and frame and monitor.id ~= quakeOn then
			quakeOn = monitor.id
			local side = 100 * quakeSide(frame)
			local width = string.format("%.2f", side / frame.width)
			local height = string.format("%.2f", side / frame.height)
			wm.launch({ "/bin/sh", "/Users/tolki/.config/omniwm/quake-size.sh", width, height }, function()
				if done then
					done()
				end
			end)
			return true
		end
	end
	return false
end

local quakeReads: { reads: { ConfigRead } } = { reads = { "monitors", "frames", "details" } }
local quakeTimer = wm.timer({ afterSeconds = 1 }, function(ctx: ConfigContext)
	sizeQuake(ctx)
end, quakeReads)
wm.on("monitor.focused", function()
	if not quakeTimer.rearm(1) then
		quakeTimer = wm.timer({ afterSeconds = 1 }, function(ctx: ConfigContext)
			sizeQuake(ctx)
		end, quakeReads)
	end
end)

wm.keymap.set(main .. "R", function(ctx: ConfigContext)
	local function toggle()
		wm.dispatch(wm.cmd.toggleQuakeTerminal())
		-- for the orange border, which OmniWM does not draw around its terminal
		wm.launch({ companion, "quake" })
	end
	if not sizeQuake(ctx, toggle) then
		toggle()
	end
end, { reads = quakeReads.reads, label = "Quake terminal" })

-- HELP AND MENUS
wm.keymap.set(main .. "J", wm.act.launch({ companion, "keymap" }))
-- The menus of the focused app, at the pointer.
wm.keymap.set(main .. "K", wm.cmd.openMenuAnywhere())
wm.keymap.set(move .. "K", wm.cmd.openSettings())
-- The pointer comes to the middle of the focused window, or of the display when
-- no window has the focus. The companion knows when the Quake terminal has it.
wm.keymap.set(main .. "U", function(ctx: ConfigContext)
	local row = windowRow(ctx.windows, ctx.windowId)
	for _, monitor in ctx.monitors or {} do
		local area = monitor.visibleFrame
		local here = if row then monitor.id == row.monitor else monitor.current
		if here and area then
			local left, right = area.x, area.x + area.width
			local bottom, top = area.y, area.y + area.height
			-- A wide column can go past the edge: only the part on the display counts.
			local frame = row and row.frame
			if frame and frame.x < right and frame.x + frame.width > left then
				left, right = math.max(left, frame.x), math.min(right, frame.x + frame.width)
				bottom, top = math.max(bottom, frame.y), math.min(top, frame.y + frame.height)
			end
			wm.launch({ companion, "point", tostring((left + right) / 2), tostring((bottom + top) / 2) })
			return
		end
	end
end, { reads = { "windows", "monitors", "frames", "details" }, label = "Pointer to the focused window" })
-- All the windows at once. A button of the mouse sends this chord too (BetterMouse).
wm.keymap.set(main .. "Y", wm.cmd.toggleOverview())
-- Zen mode, on or off: centers the focused column and dims the other windows.
wm.keymap.set(main .. "Period", wm.act.launch({ "/bin/sh", "/Users/tolki/.config/omniwm/zen.sh" }))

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
