--[[
    A slice keeps one longest test for sleepers and bodies and one for
    players, and a kind with none yet takes the other's, so the players after
    the lying share are sized by its tests until one of their own has run
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local SLEEPERS: number = 2
local SPACING: number = 10 -- Studs between neighbors, sleepers along -X and players along +X
local SLEEPER_COST: number = 3 -- Seconds of the case's clock a ray to a sleeper moves it on, since nothing else does
local PLAYER_COST: number = 1 -- And a ray to a player

-- Each part's lying share and budget and its players, every pair new and due in one slice, and by the guard the
-- sleeper and player rays it casts. Every ray is open, so a test casts one
local PARTS: { Part } = {
	-- Both sleepers end at 6, and the first player test takes the sleepers' 3, which would end at 9, past 8.5
	{ share = 8.5, budget = 8.5, players = 3, sleeperRays = 2, playerRays = 0 },
	-- One sleeper ends at 3, and a second would end at 6, past the share. The first player test takes its 3, ending
	-- at 4, and the rest their own 1, ending at 5 to 10, where an eighth would end at 11, past 10.5
	{ share = 3.5, budget = 10.5, players = 10, sleeperRays = 1, playerRays = 7 },
}

type Part = {
	share: number,
	budget: number,
	players: number,
	sleeperRays: number,
	playerRays: number,
}

return function (): (boolean, string | nil)
	for index: number, part: Part in PARTS do
		local time: number = 0 -- The case's clock, which only a cast ray moves on

		local Harness: any = Environment.load(HARNESS)
		local harness: any = Harness.new(function (_: any, server: any)
			server.antiEsp.lyingShare = part.share
		end, function (): number
			return time
		end)
		local AntiEsp: any = Harness.AntiEsp

		harness.wall = function (origin: vector, direction: vector): boolean
			time += (origin + direction).x < 0 and SLEEPER_COST or PLAYER_COST

			return false
		end

		local _, viewer: any = harness:player("Viewer", vector.zero)
		local targets: { number } = {}

		for at: number = 1, SLEEPERS do
			table.insert(targets, harness:body("Sleeper", vector.create(-SPACING * at, 0, 0)))
		end

		for at: number = 1, part.players do
			table.insert(targets, harness:body("Player", vector.create(SPACING * at, 0, 0)))
		end

		for _, target: number in targets do
			AntiEsp.isHidden(viewer, target)
		end

		harness:slice(0, part.budget)

		-- A ray's end along X tells a sleeper's test from a player's
		local sleeperRays: number = 0
		local playerRays: number = 0

		for _, ray: any in harness.rays do
			if ray.to.x < 0 then
				sleeperRays += 1
			else
				playerRays += 1
			end
		end

		if sleeperRays ~= part.sleeperRays or playerRays ~= part.playerRays then
			local expected: string = `{part.sleeperRays} and {part.playerRays}`
			return false, `Part {index} cast {sleeperRays} sleeper rays and {playerRays} player rays, not {expected}`
		end
	end

	return true, nil
end
