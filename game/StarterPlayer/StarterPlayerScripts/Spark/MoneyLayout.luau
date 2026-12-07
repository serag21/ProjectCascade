-- Hype release (H4): where the money HUD sits, per viewport. Pure (no engine
-- globals) so tests/SparkMoneyLayout.spec.luau can check it against every
-- reference viewport in ui_layout.json: on screen, no overlap with the HUD v2
-- elements or reserved touch controls (thumbstick, jump).
--   normal  (height >= 520): one column of 6 buttons under the cash counter.
--   compact (phones):        2 x 3 button grid, smaller counter, all above the thumbstick.
local MoneyLayout = {BUTTONS = 6, COMPACT_BELOW = 520}

-- -> {compact, stormTimer = {x, y, w, h}, cash = {...}, side = {...},
--     cell = {w, h}, gap, columns}
function MoneyLayout.compute(width, height)
	width = if type(width) == "number" and width == width and width > 0 then width else 1280
	height = if type(height) == "number" and height == height and height > 0 then height else 684
	if height < MoneyLayout.COMPACT_BELOW then
		local cell, gap, columns = {w = 72, h = 30}, 4, 2
		local rows = math.ceil(MoneyLayout.BUTTONS / columns)
		return {
			compact = true,
			stormTimer = {8, 34, 150, 16},
			cash = {8, 52, 150, 40},
			side = {8, 96, columns * cell.w + (columns - 1) * gap, rows * cell.h + (rows - 1) * gap},
			cell = cell, gap = gap, columns = columns,
		}
	end
	local cell, gap, columns = {w = 120, h = 44}, 6, 1
	return {
		compact = false,
		stormTimer = {14, 46, 210, 20},
		cash = {12, 68, 210, 62},
		side = {12, 138, cell.w, MoneyLayout.BUTTONS * cell.h + (MoneyLayout.BUTTONS - 1) * gap},
		cell = cell, gap = gap, columns = columns,
	}
end

return MoneyLayout
