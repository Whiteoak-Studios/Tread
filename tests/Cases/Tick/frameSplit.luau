--[[
    With the split on, a deferred tick's early part counts in the own time
    of the Heartbeat it ran in and its run in the next one's, the release
    after it leaving the added stage out, on a stand-in clock its stages move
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
local EARLY: number = 4
local RUN: number = 8
local POLL: number = 16
local GAME: number = 32

-- Each Heartbeat's share of a tick: a quarter first, then calm ticks three Heartbeats apart, each held and released
-- at the next Heartbeat, until tick 4, the first after three calm ones, defers its relay run to Heartbeat 14
local SHARES: { number } = { 0.25, 0.25, 0.25, 0.5, 0.25, 0.25, 0.5, 0.25, 0.25, 0.5, 0.25, 0.25, 0.5, 0.25, 0.25 }

-- Each Heartbeat's own time in units: the slice alone between ticks, each whole tick held at its relay run, each
-- release's poll and slice, then tick 4's early part, its deferred run and the release after it
local OWN: { number } = { 2, 2, 2, 11, 18, 2, 11, 18, 2, 11, 18, 2, 7, 10, 18 }
local WHOLE: { number } = { 2, 2, 2, 11, 50, 2, 11, 50, 2, 11, 50, 2, 7, 10, 50 } -- Each one's whole time in units
local FLAGS: { number } = { 0, 0, 0, 3, 12, 0, 3, 12, 0, 3, 12, 0, 1, 18, 12 } -- Each one's flags, as a sum of Tick's

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local frames: Frames.Frames = Frames.new(globals)
	local Tick: any = globals.require(globals.game:GetService("ReplicatedStorage").Packages.Tread.Server.Tick)
	local clock: { now: number } = { now = 0 }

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
			early = costing(EARLY),
			run = function (_: number)
				clock.now += RUN * UNIT

				Tick.hold(function (): boolean
					clock.now += POLL * UNIT

					return true
				end)
			end,
		},
	})

	Tick.useSplit(true)
	Tick.addStage("game", "relay", costing(GAME))

	for _, share: number in SHARES do
		frames:run(share / RATE)
	end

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

	return true, nil
end
