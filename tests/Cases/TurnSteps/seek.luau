--[[
    Forward playback uses only its recorded samples. A paused clip
    holds its step, while a seek or teardown clears active steps
    and the queue without a stale completion.
--]]

--!strict
local Clip = require("../../Fixtures/Playback/Clip")
local Handle = require("../../Fixtures/Client/Handle")
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local FIRST: number = 700

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	local pair: any = TurnRig.pair()
	local test: any = TurnRig.new(pair)
	local rigs: any = test.rigs
	rig.pool.module.new = function (): any
		return rigs
	end
	rig.client.turnSteps = pair
	rig.start()
	rig.handshake()

	local clip: any = Clip.new(rig)
	local function record(yaw: number): any
		return {
			slot = SLOT,
			generation = 1,
			position = vector.zero,
			yaw = math.rad(yaw),
			word = rig.word({ mode = "Ground" }),
		}
	end

	local frames: { buffer } = {
		clip.keyframe({
			tick = FIRST,
			characters = { { slot = SLOT, generation = 1, kind = "Npc", record = record(0) } },
		}),
	}

	for index: number = 1, 30 do
		local tick: number = FIRST + index
		table.insert(
			frames,
			clip.frame({ tick = tick, blocks = { { tick = tick, records = { record(index * 45) } } } })
		)
	end

	local playback: any = rig.handle:play(frames)
	local delta: number = 1 / rig.shared.rates.relay
	playback:render(0)
	playback:frame(delta)
	playback:render(2 * delta)
	local steps: any = rigs._slots[SLOT].animated.steps
	assert(steps.active == steps.left and #steps.waiting == 1, "Playback missed confirmed turns")
	-- A live teleport can name the very slot borrowed for this recorded remote
	local own: number? = rig.handle._own
	rig.handle._own = SLOT
	rig.send("Teleported", 8192)
	rig.handle._own = own
	assert(steps.active == steps.left and #steps.waiting == 1, "A live teleport interrupted the clip")
	local stale: any = steps.active.callback
	playback:frame(delta)
	assert(steps.active.speed == 2, "Fast playback failed to scale the active step")
	playback:render(2 * delta)
	playback:frame(delta)
	assert(steps.active.speed == 0 and #steps.waiting == 1, "Pausing playback advanced the queue")
	playback:render(0)
	stale()
	assert(not steps.active and #steps.waiting == 0 and steps.tick == FIRST, "Seeking backward retained turn state")
	playback:render(1.3)
	assert(
		not steps.active and #steps.waiting == 0 and steps.tick > FIRST,
		"A forward seek consumed steps across the gap"
	)
	playback:destroy()
	assert(not steps.previous and rigs._slots[SLOT] == nil, "Playback teardown failed to return the slot")
	rigs:destroy()
	return true, nil
end
