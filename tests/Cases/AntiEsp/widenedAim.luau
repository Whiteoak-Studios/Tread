--[[
    AntiEsp.useWidened pushes a moving target's side points out by its
    speed over the look-ahead from the next test while on, never moves
    aimPoints' ends, and refuses anything but true or false
--]]

--!strict
local Environment = require("../../Environment")
local Refuses = require("../../Fixtures/Codec/Refuses")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local TOLERANCE: number = 1e-6 -- Studs a ray's end may sit from where it should
local VELOCITY: vector = vector.create(6, 0, 8) -- 10 studs/s, mostly along the line toward the viewer
local REFUSAL: string = "AntiEsp.useWidened takes true or false, not on"

-- The standing target's six ends with its feet at (0, 0, -40) on a line along -Z, the viewer's right +X: widened, its
-- side points pushed out by its 10 studs/s over the harness's 0.2 s look-ahead and its torso led by its velocity over
-- it; with the side points at their true places; and with no look-ahead at all
local WIDENED: { vector } = {
	vector.create(0, 5, -40),
	vector.create(-3.4, 4, -40),
	vector.create(3.4, 4, -40),
	vector.create(1.2, 3, -38.4),
	vector.create(-2.5, 1, -40),
	vector.create(2.5, 1, -40),
}
local PLACED: { vector } = {
	vector.create(0, 5, -40),
	vector.create(-1.4, 4, -40),
	vector.create(1.4, 4, -40),
	vector.create(1.2, 3, -38.4),
	vector.create(-0.5, 1, -40),
	vector.create(0.5, 1, -40),
}
local STILL: { vector } = {
	vector.create(0, 5, -40),
	vector.create(-1.4, 4, -40),
	vector.create(1.4, 4, -40),
	vector.create(0, 3, -40),
	vector.create(-0.5, 1, -40),
	vector.create(0.5, 1, -40),
}

-- Why a list of ends differs from the one wanted, or nil when it holds the same count of the same ends
local function differ(got: { vector }, wanted: { vector }): string?
	if #got ~= #wanted then
		return `it held {#got} ends, not {#wanted}`
	end

	for index: number, finish: vector in wanted do
		if vector.magnitude(got[index] - finish) > TOLERANCE then
			return `its end {index} was {got[index]}, not {finish}`
		end
	end

	return nil
end

-- The ends of the rays the last slice cast
local function endsOf(harness: any): { vector }
	local ends: { vector } = {}
	for index: number, ray: any in harness.rays do
		ends[index] = ray.to
	end

	return ends
end

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	harness.wall = Harness.solid
	local AntiEsp: any = Harness.AntiEsp

	-- 1) Off as it starts, and a switch that is no boolean refused, leaving it off
	if AntiEsp.widenedOn() then
		return false, "The side points were widened before anything set them to be"
	end

	local refused: boolean, why: string = Refuses(REFUSAL, AntiEsp.useWidened, "on")
	if not refused then
		return false, `AntiEsp.useWidened of "on" went another way: {why}`
	elseif AntiEsp.widenedOn() then
		return false, "A refused switch widened the side points"
	end

	-- 2) On: the pair's first test casts its side points pushed out along their own sides, the torso led
	local slot: number, viewer: any = harness:player("Viewer", vector.zero)
	local target: number = harness:body("Player", vector.create(0, 0, -40))
	local state: any = harness.states[target]
	state.velocity = VELOCITY

	AntiEsp.useWidened(true)
	if not AntiEsp.widenedOn() then
		return false, "AntiEsp.widenedOn read false after AntiEsp.useWidened(true)"
	end

	AntiEsp.isHidden(viewer, target)
	harness:slice(0)

	local problem: string? = differ(endsOf(harness), WIDENED)
	if problem then
		return false, `With the side points widened, the test's rays went another way: {problem}`
	end

	-- 3) aimPoints, with no look-ahead, gives where the target stands all the same
	local eye: vector = Harness.Eye.clear(harness.states[slot], harness.world)
	local still: { vector } = {}
	AntiEsp.aimPoints(eye, state, still)

	problem = differ(still, STILL)
	if problem then
		return false, `With the side points widened, aimPoints went another way: {problem}`
	end

	-- 4) Off again: the pair's next test casts its side points at their true places, the torso still led
	AntiEsp.useWidened(false)
	AntiEsp.isHidden(viewer, target)
	AntiEsp.moved(target)
	harness:slice(0.001)

	problem = differ(endsOf(harness), PLACED)
	if AntiEsp.widenedOn() then
		return false, "AntiEsp.widenedOn read true after AntiEsp.useWidened(false)"
	elseif problem then
		return false, `With the side points at their true places, the test's rays went another way: {problem}`
	end

	return true, nil
end
