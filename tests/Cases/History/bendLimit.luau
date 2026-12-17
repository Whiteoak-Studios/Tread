--[[
    Under the shared table's hitShapes.bend a sample past it answers shapes
    tilted to the limit, up or down, in each posture that stands, while the
    history keeps the whole pitch, so a time between two samples lerps it
--]]

--!strict
local Environment = require("../../Environment")

local HISTORY: string = "src/Server/History.luau"
local SHAPES: string = "src/Step/Shapes.luau"
local STATE: string = "src/Step/State.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local SLOT: number = 0
local FEET: vector = vector.create(100, 10, 50)
local YAW: number = math.pi / 2 -- Facing -X, a whole step of the sample's yaw
local LEAN: number = 20 -- The example's whole lean limit, so it reads back exactly
local BEND: number = 40 -- Degrees
local STEEP: number = 80 -- Degrees of aim pitch past the limit
local SHALLOW: number = 20 -- Inside it; halfway to STEEP is 50, past it, where 40 and 20 would meet at 30
local HALF: number = 0.5 -- The fraction halfway between two ticks
local NEAR: number = 1e-5 -- A vector holds float32, so a placed point sits within its rounding

-- One read of the history, and the pitch its shapes must be placed at, degrees
type Read = { name: string, tick: number, posture: string, pitch: number }

local READS: { Read } = {
	{ name = "Standing and aiming up", tick = 1, posture = "Stand", pitch = BEND },
	{ name = "Standing and aiming down", tick = 2, posture = "Stand", pitch = -BEND },
	{ name = "Crouched and aiming down", tick = 3, posture = "Crouch", pitch = -BEND },
	{ name = "Between a steep aim and a shallow one", tick = 4 + HALF, posture = "Stand", pitch = BEND },
}

return function (): (boolean, string | nil)
	local History: any = Environment.load(HISTORY)
	local Shapes: any = Environment.load(SHAPES)
	local State: any = Environment.load(STATE)
	local Example: any = Environment.load(EXAMPLE)

	local shared: any = Example.shared()
	shared.hitShapes.bend = BEND
	History.start(shared, Example.server())

	local state: any = State.new()
	state.position = FEET
	state.facing = YAW
	state.lean = LEAN

	History.write(SLOT, 1, state, math.rad(STEEP))
	History.write(SLOT, 2, state, -math.rad(STEEP))
	state.posture = "Crouch"
	History.write(SLOT, 3, state, -math.rad(STEEP))
	state.posture = "Stand"
	History.write(SLOT, 4, state, math.rad(STEEP))
	History.write(SLOT, 5, state, math.rad(SHALLOW))

	for _, read: Read in READS do
		local given: any = shared.hitShapes[read.posture]
		local want: any = Shapes.cross(given)
		Shapes.place(Shapes.cross(given), want, FEET, YAW, LEAN, math.rad(read.pitch))

		local sample: any = History.sampleAt(SLOT, read.tick)
		if sample.posture ~= read.posture then
			return false, `{read.name}, the sample was placed {sample.posture}, not {read.posture}`
		elseif vector.magnitude(sample.body.to - want.body.to) > NEAR then
			return false, `{read.name}, the body's top sat at {sample.body.to}, not {want.body.to}`
		end

		for name: string, shape: any in want.zones do
			local got: any = sample.zones[name]
			if vector.magnitude(got.from - shape.from) > NEAR or vector.magnitude(got.to - shape.to) > NEAR then
				return false, `{read.name}, the {name} sat from {got.from} to {got.to}, not {shape.from} to {shape.to}`
			end
		end
	end

	return true, nil
end
