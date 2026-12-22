-- The scratchpads that hold windows, drawn like the workspaces beside them: the
-- letter that opens the scratchpad with Option, a thin line, then the icons of
-- its windows. The letters are scratchpads.labels in settings.luau. A click
-- shows or hides the scratchpad. It replaces OmniWM's own widget of this name.

local look = require("../lib/look")

local function pill(ctx: Context, scratchpad: BarScratchpad)
	local bar = ctx.data.bar
	local scale = look.scale(ctx)
	local size = look.px(ctx, "icon")
	local shown = scratchpad.revealed or scratchpad.focused
	local names = {}
	local node: { [any]: any } = {
		key = "scratchpad " .. scratchpad.id,
		gap = 5,
		h = math.max(16, bar.style.height - 4),
		radius = look.radius(6 * scale),
		fill = if shown then "foreground/0.1" else "foreground/0.04",
		border = if shown then "accent" else nil,
		borderWidth = if shown then 1 else nil,
		hover = look.hover,
		onClick = "scratchpad toggle " .. scratchpad.id,
		target = "scratchpad " .. scratchpad.id,
		menu = true,
		ui.box({ w = 3, h = 1 }),
		ui.stack({
			w = 16 * scale,
			h = size,
			look.text({
				text = scratchpad.name,
				size = look.px(ctx, "text"),
				weight = if shown then "semibold" else "medium",
				color = if shown then "foreground" else "secondaryForeground",
			}),
		}),
		ui.stack({ w = 5, h = size, ui.box({ w = 1, h = size, fill = "border" }) }),
	}
	for _, item in scratchpad.windows do
		names[#names + 1] = item.name
		node[#node + 1] = ui.icon({
			window = item.id,
			placeholder = "app.dashed",
			w = size,
			h = size,
			opacity = if item.focused then 1 else 0.5,
		})
	end
	node[#node + 1] = ui.box({ w = 3, h = 1 })
	node.help = "Option + " .. scratchpad.name .. " — " .. table.concat(names, ", ")
	return ui.row(node)
end

function render(ctx: Context)
	local bar = ctx.data.bar
	if not bar or bar.island == "active" then
		return ui.row({})
	end
	local items: { [any]: any } = { gap = 8 }
	for _, scratchpad in bar.scratchpads do
		items[#items + 1] = pill(ctx, scratchpad)
	end
	return ui.row(items)
end
