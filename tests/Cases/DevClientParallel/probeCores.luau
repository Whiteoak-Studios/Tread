--[[
    P6 through the probe's own pool and workers: each count's batches sent
    to every clone and collected, each landing arm's samples handed in, the
    line it sends, and every clone and connection gone once it has
--]]

--!strict
local Engine = require("../../Fixtures/DevClientParallel/Engine")

local LABEL: string = "Window"

-- Each count's clones asked two batches, then the landing pool's two asked each arm's start and end
local ASKED: string =
	"1: Cores Cores | 1: Cores Cores | 2: Cores Cores | 1: Land Stop Land Stop | 2: Land Stop Land Stop"

-- Two sizing runs of 10 passes take 1 ms, so the loop runs 20 passes, 2 ms. A batch sent at a Heartbeat is taken a
-- 16 ms frame later, the workers looping one after another, so one worker's wall is 18 ms and two workers' 20 ms over
-- 4 ms of loops, threads 2 x 18/20. Each landing callback holds 0.25 ms and waits 0.05 ms at its synchronize, and no
-- frame event fires between its two reads
local LINE: string = table.concat({
	"Case: P6 serial loop p50 2.000 ms at 20 passes",
	"1 worker: 2 of 2 batches, wall p50 18.000 p95 18.000 ms, start p50 16.000 ms, busy sum p50 2.000 ms, parallelism p50 0.11, threads 1.00, 2 by the next Heartbeat, 0 early",
	"2 workers: 2 of 2 batches, wall p50 20.000 p95 20.000 ms, start p50 16.000 ms, busy sum p50 4.000 ms, parallelism p50 0.20, threads 1.80, 2 by the next Heartbeat, 0 early",
	"PreSimulation arm: 4 callbacks over 2 events, synchronize wait p50 0.050 p95 0.050 ms, synchronized before the next PreRender 100.0%, PreAnimation 100.0%, PreSimulation 100.0%, PostSimulation 100.0%",
	"PostSimulation arm: 4 callbacks over 2 events, synchronize wait p50 0.050 p95 0.050 ms, synchronized before the next PreRender 100.0%, PreAnimation 100.0%, PreSimulation 100.0%, PostSimulation 100.0%",
}, "; ")

return function (): (boolean, string | nil)
	local engine: Engine.Engine = Engine.new({})
	engine.Probe.start()
	engine.open(engine.config.attributes.cores, LABEL)

	-- 1) One line, measured, under the window's label
	local sent: Engine.Line? = engine.lines[1]
	if #engine.lines ~= 1 or sent == nil then
		return false, `The probe sent {#engine.lines} lines, not 1`
	elseif sent.label ~= LABEL or not sent.measured then
		return false, `The line went under {sent.label}, measured {sent.measured}, not under {LABEL} and measured`
	elseif sent.line ~= LINE then
		return false, `The probe sent "{sent.line}", not "{LINE}"`
	end

	-- 2) Every clone was asked every batch and arm, and none stands, nor any connection, once the line is sent
	local asked: string = engine.asked()
	if asked ~= ASKED then
		return false, `The clones were asked "{asked}", not "{ASKED}"`
	elseif engine.clones() ~= 0 then
		return false, `{engine.clones()} clones stood after the probe`
	elseif engine.connections() ~= 0 then
		return false, `{engine.connections()} frame event connections held after the probe`
	end

	return true, nil
end
