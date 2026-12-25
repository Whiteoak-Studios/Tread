--[[
    At every frame rate from 30 to 240 a walking owner's drawn body and
    published eye move by the frame's own share of the walk, every frame,
    and the look turns with the frame it was read in
--]]

--!strict
local Harness = require("../../Fixtures/Predict/Harness")

local RATES: { number } = { 30, 45, 60, 120, 144, 240 } -- Frames a second
local SETTLE: number = 1 -- Seconds of the walk before a frame is judged, past the eye's rise from 0 at the spawn
local SPAN: number = 1 -- Seconds of frames judged
local TURN: number = 0.01 -- Radians the look's yaw grows by each judged frame
local MOVE_TOLERANCE: number = 1e-4 -- Studs, over float32's rounding of a place
local LOOK_TOLERANCE: number = 1e-5 -- Radians, over float32's rounding of a look

--[[
    Why a frame moved a place off the level walk along -Z, or nil
--]]

local function strayed(name: string, before: vector, after: vector, step: number): string?
	if vector.magnitude(after - before + vector.create(0, 0, step)) > MOVE_TOLERANCE then
		return `moved the {name} from {before} to {after}, not {step} studs along -Z`
	end

	return nil
end

--[[
    Walks a body straight ahead at a frame rate and gives back why a frame
    of the judged second drew it, its eye or its look wrong, or nil
--]]

local function walk(rate: number): string?
	local rig: any = Harness.new()
	local dt: number = 1 / rate
	local step: number = rig.world.settings.walk * dt
	rig.spawn()
	rig.frames(math.round(SETTLE * rate), dt)

	local body: vector = rig.Predict.state().position
	local eye: vector = rig.Predict.eye()

	for frame: number = 1, math.round(SPAN * rate) do
		local looks: number = rig.looks
		rig.view.yaw += TURN
		rig.frames(1, dt)

		local drawn: vector = rig.Predict.state().position
		local seen: vector, look: vector = rig.Predict.eye()
		local wrong: string? = strayed("body", body, drawn, step) or strayed("eye", eye, seen, step)
		if wrong then
			return `frame {frame} {wrong}`
		end

		local yaw: number = math.atan2(-look.x, -look.z)
		if math.abs(yaw - rig.view.yaw) > LOOK_TOLERANCE then
			return `frame {frame} published a look at yaw {yaw}, where the frame's was {rig.view.yaw}`
		elseif rig.looks ~= looks + 1 then
			return `frame {frame} read the game's look {rig.looks - looks} times, not once`
		end

		body, eye = drawn, seen
	end

	return nil
end

return function (): (boolean, string | nil)
	for _, rate: number in RATES do
		local wrong: string? = walk(rate)
		if wrong then
			return false, `At {rate} frames a second {wrong}`
		end
	end

	return true, nil
end
