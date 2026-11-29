--[[
    AntiEsp.rays gives the rays cast since its last call, each slice's own,
    from the open ray's place or every ray when none was open, through
    every slice of a run
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local STEP: number = 1 / 64
local SLICES: number = 12
local OPEN_BELOW: number = 3.5 -- Studs: a ray ending lower is open, so a standing pair's torso ray opens after three
local CLOSED_AFTER: number = 6 -- The slice from which every ray is blocked, so some pairs cast every ray

type Target = { kind: string, at: vector }

local TARGETS: { Target } = {
	{ kind = "Player", at = vector.create(0, 0, -40) },
	{ kind = "Player", at = vector.create(30, 0, -60) },
	{ kind = "Sleeper", at = vector.create(-30, 0, -20) },
	{ kind = "Body", at = vector.create(15, 0, 25) },
}

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	local AntiEsp: any = Harness.AntiEsp
	local closed: boolean = false

	harness.wall = function (origin: vector, direction: vector): boolean
		return closed or (origin + direction).y >= OPEN_BELOW
	end

	local own: number, viewer: any = harness:player("Viewer", vector.zero)
	local targets: { number } = {}
	for _, target: Target in TARGETS do
		table.insert(targets, harness:body(target.kind, target.at))
	end

	AntiEsp.rays()
	local total: number = 0

	-- Every pair due each slice by the viewer's own move, and one slice more after the last move
	for slice: number = 0, SLICES do
		closed = slice >= CLOSED_AFTER

		for _, target: number in targets do
			AntiEsp.isHidden(viewer, target)
		end

		if slice < SLICES then
			AntiEsp.moved(own)
		end

		harness:slice(slice * STEP)

		local counted: number = AntiEsp.rays()
		if counted ~= #harness.rays then
			return false, `Slice {slice} counted {counted} rays and cast {#harness.rays}`
		end

		total += counted
	end

	-- A run that cast nothing would match every slice's count at 0
	if total == 0 then
		return false, "No slice cast a ray"
	end

	return true, nil
end
