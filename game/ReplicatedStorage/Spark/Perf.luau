-- Lightweight self-profiler (Build 2 performance pass). Each per-frame system
-- wraps its work in Perf.begin(name) / Perf.finish(name): this records wall time
-- (os.clock) into a rolling one-second window AND opens a MicroProfiler label
-- (debug.profilebegin) so the owner's MicroProfiler shows Spark labels by name.
-- The Studio-only F8 overlay reads Perf.report(). Cheap: two clock reads per call.
local Perf = {}

local sums, counts, starts = {}, {}, {}
local windowStart = os.clock()
local last = {}

local profilebegin = debug and debug.profilebegin
local profileend = debug and debug.profileend

function Perf.begin(name)
	starts[name] = os.clock()
	if profilebegin then profilebegin(name) end
end

function Perf.finish(name)
	local t0 = starts[name]
	if profileend then profileend() end
	if not t0 then return end
	sums[name] = (sums[name] or 0) + (os.clock() - t0)
	counts[name] = (counts[name] or 0) + 1
	local now = os.clock()
	if now - windowStart >= 1 then
		last = {}
		for key, total in pairs(sums) do last[key] = {ms = total * 1000, calls = counts[key]} end
		table.clear(sums); table.clear(counts)
		windowStart = now
	end
end

-- Last full second: {name -> {ms = total ms that second, calls = n}}.
function Perf.report()
	return last
end

-- Sorted lines "name  x.xx ms/s (n)" for the overlay.
function Perf.lines(limit)
	local list = {}
	for name, v in pairs(last) do table.insert(list, {name = name, ms = v.ms, calls = v.calls}) end
	table.sort(list, function(a, b) return a.ms > b.ms end)
	local out = {}
	for i = 1, math.min(limit or 8, #list) do
		table.insert(out, string.format("%-14s %6.2f ms/s (%d)", list[i].name, list[i].ms, list[i].calls))
	end
	return out
end

return Perf
