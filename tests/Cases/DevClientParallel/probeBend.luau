--[[
    P8 through the probe's own arms, pool and workers: the off and serial
    arms on the main thread, then the stand-ins cut between two workers,
    the line it sends, and every clone, connection and stand-in gone
--]]

--!strict
local Engine = require("../../Fixtures/DevClientParallel/Engine")

local LABEL: string = "Window"
local DRAWN: number = 3
local BEND: string = "Bend"
local HOME: string = "ParallelStandIns" -- The Workspace folder an arm's stand-ins stand in

-- The two clones asked their arm's start and end, the first given two stand-ins and the second one
local ASKED: string = "1: Bend Stop | 2: Bend Stop"
local SLICES: string = "2 1"

-- The off arm's step is the 1 ms simulation alone. The serial arm solves 3 rigs at 0.2 ms and writes them at 0.1 ms
-- before it, 0.9 ms more. The workers solve 2 and 1, each waiting 0.05 ms at its synchronize before it writes, one
-- after the other, 1 ms more. Each foot read shows the step just stepped
local LINE: string = table.concat({
	"Case: P8 over 3 stand-ins, every leg bent each step, times a step summed over its workers",
	"off span p50 1.000 p95 1.000 ms over 2 steps",
	"serial added p50 0.900 p95 0.900 ms, compute p50 0.600 ms, writes p50 0.300 ms, wall p50 0.900 ms over 2 steps, in step 100.0% of 2, 0 early, foot lag 0/1/2+ steps 100.0%/0.0%/0.0% of 1 reads",
	"2 workers added p50 1.000 p95 1.000 ms, compute p50 0.600 ms, writes p50 0.300 ms, wall p50 1.000 ms over 2 steps, in step 100.0% of 4, 0 early, foot lag 0/1/2+ steps 100.0%/0.0%/0.0% of 2 reads",
}, "; ")

return function (): (boolean, string | nil)
	local engine: Engine.Engine = Engine.new({ drawn = DRAWN })
	engine.Probe.start()
	engine.open(engine.config.attributes.bend, LABEL)

	-- 1) One line, measured, under the window's label
	local sent: Engine.Line? = engine.lines[1]
	if #engine.lines ~= 1 or sent == nil then
		return false, `The probe sent {#engine.lines} lines, not 1`
	elseif sent.label ~= LABEL or not sent.measured then
		return false, `The line went under {sent.label}, measured {sent.measured}, not under {LABEL} and measured`
	elseif sent.line ~= LINE then
		return false, `The probe sent "{sent.line}", not "{LINE}"`
	end

	-- 2) Each clone was asked its arm's start, with its slice of the stand-ins, and its end
	local slices: { string } = {}
	for _, message: Engine.Sent in engine.sends do
		if message.topic == BEND then
			table.insert(slices, `{#message.args[1]}`)
		end
	end

	local asked: string = engine.asked()
	if asked ~= ASKED then
		return false, `The clones were asked "{asked}", not "{ASKED}"`
	elseif table.concat(slices, " ") ~= SLICES then
		return false, `The clones were sent slices of {table.concat(slices, " ")} stand-ins, not {SLICES}`
	end

	-- 3) No clone, connection or stand-in stays once the line is sent
	if engine.clones() ~= 0 then
		return false, `{engine.clones()} clones stood after the probe`
	elseif engine.connections() ~= 0 then
		return false, `{engine.connections()} frame event connections held after the probe`
	elseif engine.workspace:FindFirstChild(HOME) then
		return false, `The {HOME} folder stayed in the Workspace`
	end

	return true, nil
end
