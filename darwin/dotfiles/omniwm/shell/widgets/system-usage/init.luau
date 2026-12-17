-- CPU, memory and GPU usage as percentages. The bundled stats widget shows the
-- GPU only in its popout. A click opens that same popout with the details.

local look = require("../lib/look")
local stats = require("../lib/stats")

interval = stats.interval

local function reading(ctx: Context, symbol: string, value: number?)
	local scale = look.scale(ctx)
	local hot = value ~= nil and value >= 90
	return ui.row({
		gap = 4 * scale,
		look.barGlyph(ctx, { name = symbol, size = 13 * scale }),
		look.text({
			text = if value then ctx.format.percent(value / 100) else "–",
			size = 12 * scale,
			reserve = ctx.format.percent(1),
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
		gap = 10 * look.scale(ctx),
		onClick = ui.popout,
		help = "CPU, memory and GPU usage",
		reading(ctx, "cpu", data.cpu),
		reading(ctx, "memorychip", data.memory),
	}
	if data.gpu then
		props[#props + 1] = reading(ctx, "cube", data.gpu)
	end
	return look.bar(ctx, props)
end

function popout(ctx: Context)
	return stats.popout(ctx)
end
