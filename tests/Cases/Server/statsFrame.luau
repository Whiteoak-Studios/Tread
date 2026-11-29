--[[
    server:stats gives frame, the last and p95 of Tread's own time in each
    Heartbeat over 10 s, with a game's added stage left out, beside that
    stage's own times, on a stand-in clock in the tick loop the stages move
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local UNIT: number = 1 / 1024 -- Seconds of one cost unit, a power of two so every sum stays exact
local GAME: number = 16 -- The game stage's run in units, every Heartbeat

-- The anti-ESP slice's cost in units at each Heartbeat, every one of 1 to 21 once, so the p95 by nearest rank of the
-- 21 is the 20th smallest, and the newest neither the smallest nor the largest
local COSTS: { number } = { 21, 2, 3, 4, 5, 6, 1, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 7 }
local P95: number = 20

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local Tick: any = rig:require(rig.tread.Server.Tick)
	local AntiEsp: any = rig:require(rig.tread.Server.AntiEsp)
	local clock: { now: number } = { now = 0 }

	-- The tick loop's own environment, the one table the test environment gave it, holds the os it reads
	getfenv(Tick.start).os = {
		clock = function (): number
			return clock.now
		end,
	}

	-- Each anti-ESP slice runs as it would and moves the tick loop's clock by its Heartbeat's cost
	local run: any = AntiEsp.run
	AntiEsp.run = function (...: any): ...any
		clock.now += COSTS[Tick.heartbeats().count] * UNIT

		return run(...)
	end

	local server: any = rig:start()
	server:addStage("game", "relay", function (_: number)
		clock.now += GAME * UNIT
	end)

	-- 1) Before any Heartbeat the read gives frame at 0
	local before: any = server:stats()
	if type(before.frame) ~= "table" or before.frame.last ~= 0 or before.frame.p95 ~= 0 then
		return false, "A read before any Heartbeat gave no frame of 0 and 0"
	end

	-- 2) Each Heartbeat's own time is its slice, the game stage left out of it and given in its own stage times
	rig:tick(#COSTS)
	local read: any = server:stats()
	local last: number = read.frame.last / UNIT
	local p95: number = read.frame.p95 / UNIT
	local newest: number = COSTS[#COSTS]

	if last ~= newest or p95 ~= P95 then
		return false, `The read gave frame's last {last} units and its p95 {p95}, not {newest} and {P95}`
	elseif read.stages.game.last / UNIT ~= GAME or read.stages.antiEsp.last / UNIT ~= newest then
		local stages: string = `{read.stages.game.last / UNIT} and {read.stages.antiEsp.last / UNIT}`
		return false, `The game and anti-ESP stages last took {stages} units, not {GAME} and {newest}`
	end

	return true, nil
end
