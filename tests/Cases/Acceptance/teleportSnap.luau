--[[
    A teleport shorter than the owner's snap draws their body on the server's
    place at once, since its state carries a new epoch, where a correction as
    long eases from the old place, and the client tells it once
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local OWN: number = 9
local GENERATION: number = 1
local AT: vector = vector.create(0, 50, 0) -- Where the body starts, in the rig's open air
local TICK: number = 100
local FRAMES: number = 4 -- Ticks predicted before the server's state comes
local FACING: number = 0 -- The landing's facing, in steps of the turn
local NO_TIME: number = 0 -- A frame that draws the body and lets no offset ease

-- What the owner's client drew and told of a server's state a jump away
type Drawn = {
	jump: number, -- Studs from where the body was drawn to the server's place
	left: number, -- Studs from the server's place to where the next frame drew it
	told: number, -- The teleports its callback heard
	close: number, -- Studs the state's packing may move a place by
}

--[[
    Hands an owner's client the server's state after its newest command, a
    jump of half its snap from where it drew its body, with the next epoch
    and a landing told when it is a teleport, and draws it a frame of no time
--]]

local function jumped(teleported: boolean): Drawn
	local rig: any = Handle.new()
	local told: number = 0
	rig.handle:onTeleported(function (_: number)
		told += 1
	end)

	rig.handshake()
	rig.own(OWN, GENERATION)
	rig.owner(rig.body(AT, 0, TICK))
	rig.frames(FRAMES)

	local poses: { any } = rig.pool.of("pose")
	local before: vector = poses[#poses].position
	local jump: number = rig.client.smoothing.snap / 2
	local newest: number = rig.Predict.state().command
	local state: any = rig.body(before + vector.create(jump, 0, 0), newest, TICK + newest)

	if teleported then
		state.epoch += 1
		rig.send("Teleported", FACING)
	end

	rig.owner(state)
	rig.frames(1, NO_TIME)

	poses = rig.pool.of("pose")

	return {
		jump = vector.magnitude(state.position - before),
		left = vector.magnitude(poses[#poses].position - state.position),
		told = told,
		close = rig.Constants.POSITION_QUANTUM,
	}
end

return function (): (boolean, string | nil)
	-- The same jump under the same epoch is a correction, which must ease, or a snap would prove nothing of the epoch
	local corrected: Drawn = jumped(false)
	if math.abs(corrected.left - corrected.jump) > corrected.close or corrected.told ~= 0 then
		local drawn: string = `{corrected.left} studs from the server's place and told {corrected.told} teleports`
		return false, `A correction of {corrected.jump} studs was drawn {drawn}, not still where it was`
	end

	local landed: Drawn = jumped(true)
	if landed.left > landed.close then
		return false, `A teleport of {landed.jump} studs was drawn {landed.left} studs from the server's place`
	elseif landed.told ~= 1 then
		return false, `The client told its teleport {landed.told} times, not once`
	end

	return true, nil
end
