--[[
    A fall past every possible owner height, the far ends of flight,
    stale heights and an upward depenetration at the top of the range.
--]]

--!strict
local Environment = require("../../Environment")

local TICKS: number = 4000 -- At 20 Hz the empty-world fall passes -25,000 studs without a limit
local LOW: number = -16384
local HIGH: number = 16384 - 1 / 512
local SIDE: number = 8192

return function (): (boolean, string?)
	local Step: any = Environment.load("src/Step/init.luau")
	local Scene: any = Environment.load("tests/Fixtures/Step/Scene.luau")
	local casts: any = Environment.load("tests/Fixtures/Step/Collision.luau")
	local OwnerState: any = Environment.load("src/Codec/OwnerState.luau")
	local Fields: any = Environment.load("src/Codec/Fields.luau")
	local Collide: any = Environment.load("src/Step/Collide/init.luau")
	local command: any = Environment.load("src/Codec/Command.luau").new()
	local layout: any = Fields.compile({ command = {}, server = {}, rules = {}, slot = {}, held = {} })
	local limits: any = { lean = Scene.settings.lean, headCone = Scene.settings.headCone }
	local data: buffer = buffer.create(92)
	local world: any = Scene.world(casts({}))
	local peer: any = Scene.world(casts({}))
	peer.isServer = false
	local state: any = Scene.state(vector.zero, false)
	local predicted: any = Scene.state(vector.zero, false)
	local read: any = Scene.state(vector.zero, false)

	for tick: number = 1, TICKS do
		command.number = tick
		world.tick, peer.tick = tick, tick
		local landed: number = Step.advance(state, command, world)
		Step.advance(predicted, command, peer)
		local bytes: number = OwnerState.write(state, data, 0, layout, limits)
		OwnerState.read(data, 0, bytes, read, layout, limits)
		if landed ~= 0 or read.grounded or read.mode ~= "Air" or read.lands ~= 0 then
			return false, `Tick {tick} invented a landing during an empty-world fall`
		elseif read.position ~= state.position or read.velocity ~= state.velocity or read.apex ~= 0 then
			return false, `Tick {tick} changed a fall across the owner wire`
		elseif predicted.position ~= state.position or predicted.velocity ~= state.velocity then
			return false, `Tick {tick} disagreed between prediction and authority`
		end
	end

	if state.position.y ~= LOW or state.velocity.y ~= 0 or read.tick ~= TICKS then
		return false, `The fall ended at {state.position.y}, speed {state.velocity.y}, tick {read.tick}`
	end

	-- Only the blocked component stops. The next command still moves the body in open air.
	command.right = 1
	Step.advance(state, command, world)
	if state.position.x <= 0 or state.position.y ~= LOW then
		return false, "A fall through the lower limit blocked horizontal movement"
	end

	state.moveMode = "Noclip"
	state.position = vector.create(SIDE, HIGH, -SIDE)
	state.groundHeight = -25009.21875
	command.forward = 1
	command.pitch = math.pi / 4
	Step.advance(state, command, world)
	if state.position ~= vector.create(SIDE, HIGH, -SIDE) or state.velocity ~= vector.zero then
		return false, "Outward flight crossed a bound or kept its outward velocity"
	elseif state.apex ~= HIGH or state.groundHeight ~= HIGH then
		return false, "Flight left a stale apex or ground height outside the owner wire"
	end

	command.forward, command.right = -1, -1
	Step.advance(state, command, world)
	if state.position.y >= HIGH or state.position.x >= SIDE or state.position.z <= -SIDE then
		return false, "Inward flight could not leave the upper corner"
	end

	-- None of the upward candidates is representable. A lateral candidate is clear.
	state.position = vector.create(0, HIGH, 0)
	world.collision.overlap = function (center: vector, _: vector): boolean
		return center.x == 0 and center.z == 0 and center.y <= HIGH + Scene.settings.standing / 2
	end
	local stuck: number? = Collide.depenetrate(state, world, true)
	if stuck or state.position.y ~= HIGH or state.position == vector.create(0, HIGH, 0) then
		return false, "Depenetration chose an unencodable rise or missed every valid lateral spot"
	end

	return true, nil
end
