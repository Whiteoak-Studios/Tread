--[[
    Each Heartbeat's own time is its whole time less the runs of the stage
    Tick.addStage added, polls that end no hold and the slices included, on
    a stand-in clock its stages move, and the frame times walk back from it
--]]

--!strict
local Environment = require("../../Environment")
local Frames = require("../../Fixtures/Server/Frames")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local RATE: number = 20
local CATCH_UP: number = 2
local UNIT: number = 1 / 1024 -- Seconds of one cost unit, a power of two so every sum stays exact

-- Each run's cost in units, a power of two each so a sum names its parts
local BEFORE: number = 1
local SLICE: number = 2
local RUN: number = 8
local POLL: number = 16
local GAME: number = 32

-- Each Heartbeat's share of a tick: the slice alone; tick 1; ticks 2 and 3 caught up; tick 4, which holds; its poll
-- answering false; its poll answering true, the release running the game stage and then the slice
local SHARES: { number } = { 0.25, 1, 2, 1, 0.25, 0.25 }
local HOLDS: number = 4 -- The tick the relay stage holds
local POLL_FALSE: number = 5 -- The Heartbeat whose poll answers false

local OWN: { number } = { 2, 11, 20, 11, 16, 18 } -- Each Heartbeat's own time in units, the game stage's runs left out
local WHOLE: { number } = { 2, 43, 84, 11, 16, 50 } -- Each Heartbeat's whole time in units
local FLAGS: { number } = { 0, 1, 1, 3, 6, 12 } -- Each Heartbeat's flags, as a sum of Tick's
local NEWEST: string = "18,16,11,20,11,2" -- The frame times in units, newest first

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local frames: Frames.Frames = Frames.new(globals)
	local Tick: any = globals.require(globals.game:GetService("ReplicatedStorage").Packages.Tread.Server.Tick)
	local clock: { now: number } = { now = 0 }
	local beat: number = 0

	-- The tick loop's own environment, the one table the test environment gave it, holds the os it reads
	getfenv(Tick.start).os = {
		clock = function (): number
			return clock.now
		end,
	}

	-- A stage's run that moves the stand-in clock by its cost
	local function costing(units: number): (tick: number) -> ()
		return function (_: number)
			clock.now += units * UNIT
		end
	end

	Tick.start(RATE, CATCH_UP, {
		{ name = "before", run = costing(BEFORE) },
		{ name = "slices", between = true, run = costing(SLICE) },
		{
			name = "relay",
			run = function (tick: number)
				clock.now += RUN * UNIT

				if tick == HOLDS then
					Tick.hold(function (): boolean
						clock.now += POLL * UNIT

						return beat ~= POLL_FALSE
					end)
				end
			end,
		},
	})

	Tick.addStage("game", "relay", costing(GAME))

	for index: number, share: number in SHARES do
		beat = index
		frames:run(share / RATE)
	end

	-- 1) Each Heartbeat's own time, its whole time and its flags, the ring filling from its start
	local beats: any = Tick.heartbeats()
	for index: number = 1, #SHARES do
		local own: number = beats.own[index] / UNIT
		local whole: number = beats.times[index] / UNIT
		local flags: number = beats.flags[index]

		if own ~= OWN[index] or whole ~= WHOLE[index] or flags ~= FLAGS[index] then
			local expected: string = `{OWN[index]} of {WHOLE[index]} flagged {FLAGS[index]}`
			return false, `Heartbeat {index}'s own time was {own} units of {whole} flagged {flags}, not {expected}`
		end
	end

	-- 2) The frame times, newest first, every Heartbeat in them since all six together span under a second
	local last: number, times: { number } = Tick.frameTimes()
	local units: { number } = {}
	for _, seconds: number in times do
		table.insert(units, seconds / UNIT)
	end

	local got: string = table.concat(units, ",")
	if last / UNIT ~= OWN[#OWN] or got ~= NEWEST then
		return false, `The frame times gave {last / UNIT} units last and {got}, not {OWN[#OWN]} and {NEWEST}`
	end

	return true, nil
end
