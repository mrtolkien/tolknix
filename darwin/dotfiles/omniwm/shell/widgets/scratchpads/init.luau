-- The scratchpads that hold windows: one quiet group of window icons. The
-- windows of a scratchpad share an outline when there are several of them. The
-- scratchpad on screen gets the accent outline and shows the letter that opens it
-- with the window key; the letters are scratchpads.labels in settings.luau. A click shows
-- or hides the scratchpad. It replaces OmniWM's own widget of this name.

local look = require("../lib/look")

local function member(ctx: Context, scratchpad: BarScratchpad, height: number)
	local scale = look.scale(ctx)
	local size = look.px(ctx, "icon")
	local shown = scratchpad.revealed or scratchpad.focused
	local outlined = shown or #scratchpad.windows > 1
	local names = {}
	local node: { [any]: any } = {
		key = "scratchpad " .. scratchpad.id,
		gap = 4,
		h = height - 4,
		radius = look.radius(5 * scale),
		fill = if shown then "foreground/0.1" else nil,
		border = if shown then "accent" elseif outlined then "foreground/0.35" else nil,
		borderWidth = if outlined then 1 else nil,
		hover = look.hover,
		animate = 0.15,
		onClick = "scratchpad toggle " .. scratchpad.id,
		target = "scratchpad " .. scratchpad.id,
		menu = true,
		ui.box({ w = 2, h = 1 }),
	}
	if shown then
		node[#node + 1] = ui.stack({
			w = 14 * scale,
			h = size,
			look.text({
				text = scratchpad.name,
				size = look.px(ctx, "text"),
				weight = "semibold",
				color = "foreground",
			}),
		})
	end
	for _, item in scratchpad.windows do
		names[#names + 1] = item.name
		node[#node + 1] = ui.icon({
			window = item.id,
			placeholder = "app.dashed",
			w = size,
			h = size,
			opacity = if shown then 1 else 0.55,
		})
	end
	node[#node + 1] = ui.box({ w = 2, h = 1 })
	node.help = "⌃⌥" .. scratchpad.name .. " — " .. table.concat(names, ", ")
	return ui.row(node)
end

function render(ctx: Context)
	local bar = ctx.data.bar
	if not bar or bar.island == "active" or #bar.scratchpads == 0 then
		return ui.box({ w = 0, h = 0 })
	end
	local height = math.max(16, bar.style.height - 4)
	local group: { [any]: any } = {
		gap = 2,
		h = height,
		radius = look.radius(6 * look.scale(ctx)),
		fill = "foreground/0.04",
		ui.box({ w = 1, h = 1 }),
	}
	for _, scratchpad in bar.scratchpads do
		group[#group + 1] = member(ctx, scratchpad, height)
	end
	group[#group + 1] = ui.box({ w = 1, h = 1 })
	return ui.row(group)
end
