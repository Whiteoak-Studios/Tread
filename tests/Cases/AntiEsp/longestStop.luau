--[[
    A slice starts no test that its longest so far says would end past its
    budget, so only a test longer than any before it ends late, and a fresh
    slice runs its first while any time is left, on the case's own clock
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local PLAYERS: number = 6
local SPACING: number = 10 -- Studs between neighboring players along X
local STEP: number = 0.05 -- Seconds of the schedule's clock between slices, inside the example's fail-open
local TOLERANCE: number = 1e-6 -- Studs a ray's end may sit from a player's X and still be at it
local NEAREST: { number } = { 10, 20 } -- Where the first slice's rays end along X, nearest first

-- Each slice's rays in order, each moving the case's clock on by its cost in seconds, since nothing else moves it,
-- then the slice's budget, and by the guard the rays it casts and the seconds it spans. Every ray is open, so a
-- test casts one
local SLICES: { Slice } = {
	-- Tests end at 1 and 4, and a third would end at 7 by the longest, 3, past the budget though it would take 1
	{ costs = { 1, 3, 1, 1, 1, 1 }, budget = 6.5, rays = 2, spans = 4 },
	-- The third starts at 2 by a longest of 1 and takes 4, the one way left to end late
	{ costs = { 1, 1, 4, 1, 1, 1 }, budget = 3.5, rays = 3, spans = 6 },
	-- A fresh slice, which the last one's 4 sizes nothing in: tests end at 1, 2 and 3, and a fourth would at 4
	{ costs = { 1, 1, 1, 1, 1, 1 }, budget = 3.5, rays = 3, spans = 3 },
	-- Its first test, on a budget shorter than it
	{ costs = { 1, 1, 1, 1, 1, 1 }, budget = 0.5, rays = 1, spans = 1 },
}

type Slice = {
	costs: { number },
	budget: number,
	rays: number,
	spans: number,
}

return function (): (boolean, string | nil)
	local time: number = 0 -- The case's clock, which only a cast ray moves on
	local costs: { number } = {}
	local cast: number = 0

	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new(nil, function (): number
		return time
	end)
	local AntiEsp: any = Harness.AntiEsp

	harness.wall = function (_: vector, _: vector): boolean
		cast += 1
		time += costs[cast]

		return false
	end

	local own: number, viewer: any = harness:player("Viewer", vector.zero)
	local targets: { number } = {}

	for index: number = 1, PLAYERS do
		table.insert(targets, harness:body("Player", vector.create(SPACING * index, 0, 0)))
	end

	for index: number, slice: Slice in SLICES do
		-- Every pair asked and due at once: new at the first slice, and by its viewer's move after it
		for _, target: number in targets do
			AntiEsp.isHidden(viewer, target)
		end

		if index > 1 then
			AntiEsp.moved(own)
		end

		costs = slice.costs
		cast = 0
		local began: number = time
		harness:slice((index - 1) * STEP, slice.budget)

		if #harness.rays ~= slice.rays then
			return false, `Slice {index}, on a budget of {slice.budget} s, cast {#harness.rays} rays, not {slice.rays}`
		elseif time - began ~= slice.spans then
			return false, `Slice {index} spanned {time - began} s of the case's clock, not {slice.spans}`
		end

		if index == 1 then
			for at: number, x: number in NEAREST do
				if math.abs(harness.rays[at].to.x - x) > TOLERANCE then
					return false, `The first slice's ray {at} ended at X {harness.rays[at].to.x}, not {x}`
				end
			end
		end
	end

	return true, nil
end
