--[[
    G1's pure module for a case, mounted as the dev place has it, with Lune's
    casts over the case's own parts, the dev shared table, scripted draws, and
    a run context whose clock stands in and whose overlap asks are kept
--]]

--!strict
local DevServer = require("../DevServer/Harness")
local DevShared = require("../DevShared/Harness")

local CLOCK_STEP: number = 1e-6 -- Seconds the stand-in clock moves at each read

-- A fixture part as Lune's casts read it, axis-aligned
export type Part = { name: string, center: vector, size: vector, tilt: number }

export type Loaded = {
	G1: any,
	config: any, -- The run's config as the place has it
	Seeded: any,
	World: any,
	State: any,
	casts: (parts: { Part }) -> any, -- Lune's casts over parts
	shared: any, -- The dev shared table
}

-- A run's context, with every center the overlap query was asked of in order and the pauses it took
export type Walk = {
	context: any,
	centers: { vector },
	pauses: number,
}

local Harness = {}

-- G1, its config and what a case builds a run with, all from one fake game but the shared table
function Harness.load(): Loaded
	local loaded: DevServer.Loaded = DevServer.load()
	local scripts: any = loaded.game:GetService("ServerScriptService")
	local tread: any = loaded.game:GetService("ReplicatedStorage").Packages.Tread

	return {
		G1 = loaded.require(scripts.Server.G1),
		config = loaded.require(scripts.Server.Config.G1Walks),
		Seeded = loaded.require(scripts.Server.Bots.Seeded),
		World = loaded.require(tread.Step.World),
		State = loaded.require(tread.Step.State),
		casts = loaded.require(scripts.Fixtures.Step.Collision),
		shared = DevShared.load().shared,
	}
end

-- An axis-aligned part by its center and size
function Harness.part(center: vector, size: vector): Part
	return { name = "Part", center = center, size = size, tilt = 0 }
end

-- Draws that give a list in order and then one number for ever, and how many have been drawn
function Harness.scripted(list: { number }, after: number): (() -> number, () -> number)
	local drawn: number = 0

	local function draw(): number
		drawn += 1

		return list[drawn] or after
	end

	local function count(): number
		return drawn
	end

	return draw, count
end

--[[
    A run's context over Lune's casts on the parts, the place's config with
    the case's overrides, the island's box and the draws given. Its clock
    moves a microsecond each read, so every timed step takes one
--]]

function Harness.context(
	loaded: Loaded,
	parts: { Part },
	overrides: { [string]: any },
	low: vector,
	high: vector,
	draws: () -> number
): Walk
	local config: any = table.clone(loaded.config)
	for key: string, value: any in overrides do
		config[key] = value
	end

	local collision: any = loaded.casts(parts)
	local overlap: (center: vector, size: vector) -> boolean = collision.overlap
	local now: number = 0
	local walk: Walk = { context = nil, centers = {}, pauses = 0 }

	collision.overlap = function (center: vector, size: vector): boolean
		table.insert(walk.centers, center)

		return overlap(center, size)
	end

	walk.context = {
		shared = loaded.shared,
		collision = collision,
		config = config,
		low = low,
		high = high,
		draws = draws,

		clock = function (): number
			now += CLOCK_STEP

			return now
		end,

		pause = function ()
			walk.pauses += 1
		end,
	}

	return walk
end

-- A server world over a context's casts, as a run builds its own
function Harness.world(loaded: Loaded, context: any): any
	local shared: any = loaded.shared

	return loaded.World.new(shared.step, shared.rates.simulation, context.collision, nil, shared.rules, true)
end

return Harness
