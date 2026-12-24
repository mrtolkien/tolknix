-- The windows of the workspace shown on this display, in layout order: tiled
-- windows first, then floating ones. The focused window shows its title beside
-- its icon, cut to `maxChars` characters, and a click on it opens the app's
-- menu. A click on another icon focuses that window.
--
-- Windows that share a Niri column (a stack or tabs) sit together in one
-- outlined group, so a tabbed column shows how many windows it holds. Tabs have
-- their own colour; a tabbed column with a single window is no group yet, so
-- init.luau tells about it through the "tabbed" variable.

local look = require("../lib/look")

-- OmniWM takes "/0.18" after a theme colour only: a hex colour holds its opacity
-- in two more digits.
local TABS = "#cba6f7"
local TABS_FILL = "#cba6f72e"

local function trimmed(text: string, limit: number): string
	local length = utf8.len(text)
	if not length or length <= limit then
		return text
	end
	local cut = utf8.offset(text, limit + 1)
	return string.sub(text, 1, (cut or #text + 1) - 1) .. "…"
end

local function shownWorkspace(ctx: Context): BarWorkspace?
	local bar = ctx.data.bar
	if not bar then
		return nil
	end
	for _, workspace in bar.workspaces do
		if workspace.focused then
			return workspace
		end
	end
	return nil
end

local function titleOf(item: BarItem): string
	for _, window in item.windows do
		if window.focused and window.title ~= "" then
			return window.title
		end
	end
	local first = item.windows[1]
	return if first and first.title ~= "" then first.title else item.name
end

function render(ctx: Context)
	local workspace = shownWorkspace(ctx)
	if not workspace or #workspace.windows == 0 then
		return ui.box({ w = 0, h = 0 })
	end
	local settings = ctx.data.settings or {}
	local limit = math.floor(tonumber(settings.maxChars) or 40)
	local scale = look.scale(ctx)
	local size = 18 * scale
	local props: { [any]: any } = { gap = 4 * scale }
	local group: { [any]: any }? = nil
	local groupColumn: number? = nil
	local function place(element)
		if group then
			group[#group + 1] = element
		else
			props[#props + 1] = element
		end
	end
	-- Columns holding more than one window: a stack or tabs.
	local perColumn: { [number]: number } = {}
	local tabbed: { [number]: boolean } = {}
	for _, item in workspace.windows do
		if item.column ~= nil then
			perColumn[item.column] = (perColumn[item.column] or 0) + 1
			tabbed[item.column] = tabbed[item.column] or item.activeTab == true
		end
	end
	local vars = ctx.data.vars or {}
	local focusInTabs = vars["tabbed"] == "1"
	for _, item in workspace.windows do
		local shared = item.column ~= nil and (perColumn[item.column] or 0) > 1
		-- Open a group for a run of windows in the same shared column.
		if not shared or item.column ~= groupColumn then
			if group then
				props[#props + 1] = ui.row(group)
				group = nil
			end
			groupColumn = if shared then item.column else nil
			if shared then
				group = {
					gap = 2 * scale,
					pad = 1 * scale,
					radius = look.radius(6 * scale),
					border = if tabbed[item.column :: number] then TABS else "foreground/0.35",
					borderWidth = if tabbed[item.column :: number] then 1.5 else 1,
					fill = if tabbed[item.column :: number] then TABS_FILL else nil,
				}
			end
		end
		local icon = ui.icon({
			app = item.bundle,
			window = item.id,
			w = size,
			h = size,
			placeholder = "app.dashed",
			opacity = if item.focused then 1 else 0.45,
		})
		if item.focused then
			local title = titleOf(item)
			local label: { [any]: any } = {
				key = item.id,
				gap = 5 * scale,
				pad = 2 * scale,
				radius = look.radius(4 * scale),
				hover = look.hover,
				help = item.name .. " — " .. title,
				onClick = "menu app",
				icon,
			}
			if focusInTabs then
				label[#label + 1] = ui.symbol({
					name = "rectangle.stack.fill",
					w = 13 * scale,
					h = 13 * scale,
					color = TABS,
				})
				if not shared then
					label.border = TABS
					label.borderWidth = 1.5
				end
			end
			label[#label + 1] = look.text({ text = trimmed(title, limit), size = 13 * scale, weight = "medium" })
			place(ui.row(label))
		else
			place(ui.stack({
				key = item.id,
				w = size + 4 * scale,
				h = size + 4 * scale,
				radius = look.radius(4 * scale),
				hover = look.hover,
				help = item.name .. " — " .. titleOf(item),
				onClick = "window focus " .. item.id,
				icon,
			}))
		end
	end
	if group then
		props[#props + 1] = ui.row(group)
	end
	return look.bar(ctx, props)
end
