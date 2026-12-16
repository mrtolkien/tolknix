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

-- LAUNCHERS
-- Raycast stands in for Vicinae and owns Command + Space. The Leader Key
-- extension is the same one as on Linux, on the same chord.
wm.keymap.set(
	"Control+Option+Shift+Command+Space",
	wm.act.launch({ "/usr/bin/open", "-g", "raycast://extensions/akshay_k/vim-leader-key/leader-key" })
)
wm.keymap.set(
	"Shift+Command+V",
	wm.act.launch({ "/usr/bin/open", "-g", "raycast://extensions/raycast/clipboard-history/clipboard-history" })
)

-- PROGRAMS
wm.keymap.set(main .. "Q", wm.cmd.closeFocusedWindow())
wm.keymap.set(main .. "Return", wm.act.launch({ "/bin/sh", "-c", 'open -a Ghostty "$HOME"' }))
wm.keymap.set(
	main .. "Z",
	wm.act.launch({ "/Applications/Handy.app/Contents/MacOS/handy", "--toggle-transcription" })
)

-- TILING AND WINDOW MOVEMENT
-- OSEN forms a directional diamond on the physical keyboard.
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

-- GROUPS
-- A tabbed column stands in for a Hyprland group.
wm.keymap.set(main .. "C", wm.cmd.focusWindow("up-or-bottom"))
wm.keymap.set(main .. "P", wm.cmd.focusWindow("down-or-top"))
wm.keymap.set(move .. "C", wm.cmd.moveWindowUp())
wm.keymap.set(move .. "P", wm.cmd.moveWindowDown())
wm.keymap.set(main .. "Minus", wm.cmd.toggleColumnTabbed())

-- WINDOW STATE
wm.keymap.set(main .. "X", wm.cmd.toggleFocusedWindowFloating())
wm.keymap.set(main .. "V", wm.cmd.toggleFullscreen())

-- WORKSPACES
-- W/F occupy the Page Up/Page Down positions of the Nav layer.
wm.keymap.set(main .. "W", wm.cmd.switchWorkspace("prev"))
wm.keymap.set(main .. "F", wm.cmd.switchWorkspace("next"))
wm.keymap.set(move .. "W", wm.cmd.moveToWorkspace("up"))
wm.keymap.set(move .. "F", wm.cmd.moveToWorkspace("down"))

-- WINDOW RULES, as in hypr/rules.lua: the chat applications and the music
-- share one workspace.
for _, bundleId in { "com.automattic.beeper.desktop", "com.todoist.mac.Todoist", "com.hnc.Discord", "com.github.th-ch.youtube-music" } do
	wm.rule({ bundleId = bundleId, assignToWorkspace = "9" })
end
