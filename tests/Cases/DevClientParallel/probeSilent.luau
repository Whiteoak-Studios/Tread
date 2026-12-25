--[[
    A worker that never hands in its landing samples is still asked, and
    P6 reports it once the result wait has passed, within the frame that
    passed it, its counts kept and the rest of the window left unmeasured
--]]

--!strict
local Engine = require("../../Fixtures/DevClientParallel/Engine")

local LABEL: string = "Window"
local SILENT: number = 2 -- The worker index that takes no Stop
local STOP: string = "Stop"
local MILLISECONDS: number = 1000

-- Both landing clones asked the first arm's start and end, the second answering neither, and the second arm never sent
local ASKED: string = "1: Cores Cores | 1: Cores Cores | 2: Cores Cores | 1: Land Stop | 2: Land Stop"

-- The counts as the probe measures them with every worker answering, then what stopped the first landing arm
local LINE: string = table.concat({
	"Case: P6 serial loop p50 2.000 ms at 20 passes",
	"1 worker: 2 of 2 batches, wall p50 18.000 p95 18.000 ms, start p50 16.000 ms, busy sum p50 2.000 ms, parallelism p50 0.11, threads 1.00, 2 by the next Heartbeat, 0 early",
	"2 workers: 2 of 2 batches, wall p50 20.000 p95 20.000 ms, start p50 16.000 ms, busy sum p50 4.000 ms, parallelism p50 0.20, threads 1.80, 2 by the next Heartbeat, 0 early",
	"then the PreSimulation arm stopped short: waiting for the samples of 2 workers took past its 0.25 s",
}, "; ")

return function (): (boolean, string | nil)
	local engine: Engine.Engine = Engine.new({ silent = { [SILENT] = { [STOP] = true } } })
	engine.Probe.start()
	engine.open(engine.config.attributes.cores, LABEL)

	-- 1) One line, unmeasured, the counts kept and the silent worker's wait named
	local sent: Engine.Line? = engine.lines[1]
	if #engine.lines ~= 1 or sent == nil then
		return false, `The probe sent {#engine.lines} lines, not 1`
	elseif sent.label ~= LABEL or sent.measured then
		return false, `The line went under {sent.label}, measured {sent.measured}, not under {LABEL} and unmeasured`
	elseif sent.line ~= LINE then
		return false, `The probe sent "{sent.line}", not "{LINE}"`
	end

	-- 2) The silent worker was asked like the other
	local asked: string = engine.asked()
	if asked ~= ASKED then
		return false, `The clones were asked "{asked}", not "{ASKED}"`
	end

	-- 3) Reported once the wait passed, within the frame that passed it: each frame moves the clock its own time, the
	-- simulation's, and the silent worker's still connected callback's hold and synchronize
	local stopped: number? = nil
	for _, message: Engine.Sent in engine.sends do
		if message.worker == SILENT and message.topic == STOP then
			stopped = message.at
		end
	end

	local wait: number = engine.config.resultWait
	local frame: number = Engine.FRAME + Engine.SIMULATE + engine.config.landing.holdMs / MILLISECONDS + Engine.SYNC
	local waited: number = sent.at - (stopped or math.huge)
	if not (waited >= wait and waited < wait + frame) then
		return false, `The silent worker was reported {waited} s after its Stop, not within its {wait} s and a frame`
	end

	-- 4) Its clone and the callback it still held went with the pool
	if engine.clones() ~= 0 then
		return false, `{engine.clones()} clones stood after the probe`
	elseif engine.connections() ~= 0 then
		return false, `{engine.connections()} frame event connections held after the probe`
	end

	return true, nil
end
