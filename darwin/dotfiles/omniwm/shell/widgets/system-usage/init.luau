-- The Mac is one SoC, so the widget shows the M5 Ultra logo followed by the load
-- of its parts, each named in text: CPU, GPU, RAM and DISK. The bundled stats
-- widget shows the GPU and the disk only in its popout. A click opens a popout
-- with the same readings, the network rates and the same text labels.

local look = require("../lib/look")
local stats = require("../lib/stats")

interval = stats.interval

-- Apple's own M5 Ultra artwork, cut to a square and rounded like the original.
local LOGO = omniwm.asset("@self/m5-ultra.png")

local function mark(ctx: Context, size: number)
	local scale = look.scale(ctx)
	return ui.image({ image = LOGO, w = size * scale, h = size * scale, radius = size / 4.5 * scale })
end

local function reading(ctx: Context, label: string, value: number?)
	local scale = look.scale(ctx)
	local hot = value ~= nil and value >= 90
	return ui.row({
		gap = 3 * scale,
		look.text({ text = label, size = 9 * scale, role = "secondary" }),
		look.text({
			text = if value then ctx.format.percent(value / 100) else "–",
			size = 12 * scale,
			-- Two digits wide, so that a short reading does not shift its neighbours.
			reserve = "00%",
			color = if hot then "warning" else nil,
		}),
	})
end

function render(ctx: Context)
	local data = ctx.data
	-- `display` names the one display that shows the readings; empty shows them
	-- on every display.
	local only = tostring((data.settings or {}).display or "")
	if only ~= "" and data.bar and data.bar.monitor ~= only then
		return ui.box({ w = 0, h = 0 })
	end
	local props: { [any]: any } = {
		gap = 8 * look.scale(ctx),
		onClick = ui.popout,
		help = "CPU, GPU, memory and disk usage",
		mark(ctx, 24),
		reading(ctx, "CPU", data.cpu),
	}
	if data.gpu then
		props[#props + 1] = reading(ctx, "GPU", data.gpu)
	end
	props[#props + 1] = reading(ctx, "RAM", data.memory)
	if data.disk then
		props[#props + 1] = reading(ctx, "DISK", data.disk)
	end
	return look.bar(ctx, props)
end

-- The names shown in the popout, in the order of the bar.
local LABELS = {
	cpu = "CPU",
	gpu = "GPU",
	memory = "RAM",
	disk = "DISK",
	down = "Download",
	up = "Upload",
}
local ORDER = { "cpu", "gpu", "memory", "disk", "down", "up" }

function popout(ctx: Context)
	local model = stats.model(ctx)
	local width = look.width
	local byKey = {}
	for _, row in model.rows do
		byKey[row.key] = row
	end
	local rows = { w = width, gap = 12 }
	for _, key in ORDER do
		local row = byKey[key]
		if row then
			rows[#rows + 1] = ui.row({
				w = width - 24,
				gap = 8,
				look.text({ text = LABELS[key], size = 13, grow = 1 }),
				look.text({ text = row.text, size = 13, reserve = "000.0 MB/s" }),
				if row.history
					then stats.sparkline(row.history, 80, 18, "accent")
					elseif model.graph then ui.box({ w = 80, h = 18 })
					else nil,
			})
		end
	end
	return look.panel(ctx, {
		w = width + 28,
		ui.column({
			w = width,
			gap = 12,
			center = false,
			ui.row({ gap = 12, mark(ctx, 56), look.heading("System") }),
			look.group(rows),
		}),
	})
end
