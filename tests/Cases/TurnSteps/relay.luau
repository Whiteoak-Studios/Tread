--[[
    A real mock relay drives only confirmed yaw on the live client.
    A culled player holds no steps through a reveal, and the slot
    loops a sleeping fall then wakes on the same rig.
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local FIRST: number = 50
local LIFE: number = 1
local WAIT: number = 6 -- Frames past the render delay
local TOP: number = 64 -- Studs high enough for a fall that spans a full wait
local FALL: number = 45 -- Frames past the end of the fall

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
	rig.slots({ { slot = SLOT, generation = LIFE, rig = "A" } })

	local tick: number = FIRST
	local function send(yaw: number, height: number, reveal: string?)
		local reveals: { any } = {}
		if reveal then
			table.insert(reveals, { slot = SLOT, generation = LIFE, kind = reveal })
		end

		rig.relay({
			tick = tick,
			reveals = reveals,
			records = {
				{
					slot = SLOT,
					generation = LIFE,
					position = vector.create(0, height, 0),
					yaw = math.rad(yaw),
					word = rig.word({}),
				},
			},
		})
		rig.frames(WAIT)
		tick += WAIT
	end

	send(0, TOP, "Player")
	local entry: any = rigs._slots[SLOT]
	local animated: any = entry.animated
	local steps: any = animated.steps
	assert(steps.tick == FIRST, "The first reveal was not the seed")
	send(45, TOP)
	assert(
		steps.tick == FIRST + WAIT and steps.active == steps.left and #steps.waiting == 0,
		"The next confirmed sample did not play exactly once"
	)
	rig.frames(WAIT)
	tick += WAIT
	assert(steps.left.plays == 1 and #steps.waiting == 0 and steps.remainder == 0, "Extrapolated facing created a step")
	send(90, TOP)
	assert(#steps.waiting == 1, "The following confirmed turn failed to queue")
	rig.relay({ tick = tick, hides = { { slot = SLOT, generation = LIFE, culled = true } } })
	rig.frames(WAIT)
	tick += WAIT
	assert(entry.frozen and steps.active == nil and steps.tick == nil, "A culled rig kept step state")
	send(-90, TOP, "Player")
	assert(not entry.frozen and not steps.active, "The new stretch inherited the old yaw")
	send(0, TOP)
	assert(steps.active, "The second confirmed interval lost a turn")
	send(0, TOP, "Sleeper")
	assert(animated.tracks.downed.Looped and not steps.previous, "Sleep failed to interrupt the turn")
	send(90, 0, "Sleeper")
	local dropping: number = entry.placed.y
	assert(
		dropping > 0 and dropping < TOP and animated.playing == animated.tracks.downed,
		"The sleeper lost its prone clip in flight"
	)
	rig.frames(FALL)
	tick += FALL
	assert(entry.placed.y == 0 and animated.tracks.downed.Looped, "The sleeper did not settle on the lower surface")
	send(0, 0, "Player")
	assert(
		rigs._slots[SLOT] == entry and animated.playing == animated.tracks.idle and not animated.tracks.downed.Looped,
		"Waking failed to restore the same rig and authored loop flag"
	)
	rigs:destroy()
	return true, nil
end
