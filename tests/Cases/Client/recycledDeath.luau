--[[
    A death before a reused rig's first pose must never mount the rig
    where the previous player stood. The body's first record places it.
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local TurnRig = require("../../Trials/TurnRig")

local FIRST: number = 3
local NEXT: number = 5
local BODY: number = 7
local LIFE: number = 1
local START: number = 50
local SETTLE: number = 6 -- Frames that carry the render time past each relay
local BEFORE: vector = vector.create(75, 0, 0)
local AFTER: vector = vector.create(-11, 0, 0)
local LYING: vector = vector.create(-12, 0, 0)

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(nil, nil, true)
	local rigs: any = test.rigs
	local rig: any = Handle.new({ start = false })
	rig.pool.module.new = function (): any
		return rigs
	end

	local client: any = rig.start()
	local spawns: { any } = {}
	local despawns: { any } = {}
	client:onSpawned(function (slot: any, _: any)
		table.insert(spawns, slot)
	end)
	client:onDespawned(function (slot: any)
		table.insert(despawns, slot)
	end)

	local function reveal(slot: number, tick: number, kind: string, at: vector)
		rig.relay({
			tick = tick,
			reveals = { { slot = slot, generation = LIFE, kind = kind } },
			records = { { slot = slot, generation = LIFE, position = at, word = rig.word({}) } },
		})
	end

	rig.handshake()
	rig.slots({
		{ slot = FIRST, generation = LIFE, rig = "A" },
		{ slot = NEXT, generation = LIFE, rig = "A" },
		{ slot = BODY, generation = LIFE, rig = "A" },
	})
	reveal(FIRST, START, "Player", BEFORE)
	rig.frames(SETTLE)
	local model: any = client._models[FIRST]
	assert(model.Parent and rigs:placeOf(FIRST) == BEFORE, "The first player was never drawn")
	rig.relay({ tick = START + SETTLE, hides = { { slot = FIRST, generation = LIFE, culled = true } } })
	rig.frames(SETTLE)
	assert(not model.Parent and not client._kept[FIRST], "A hidden player stayed in the scene")
	assert(#client._world.bodies == 0 and #despawns == 1, "A hidden player still blocks or missed its despawn")

	-- No render frame between this reveal and the death
	reveal(NEXT, START + 2 * SETTLE, "Player", AFTER)
	assert(client._models[NEXT] == model and not rigs:placeOf(NEXT), "The test needs a fresh slot on the same rig")
	rig.death(NEXT, LIFE, BODY, LIFE, vector.zero)
	rig.frames(SETTLE)
	assert(not model.Parent, "A death mounted the previous player's rig before the body had a position")
	assert(#despawns == 2 and despawns[2] == spawns[2], "The second player did not despawn once")
	assert(#spawns == 3 and spawns[3].id == BODY and client._models[BODY] == model, "The body lost its rig")

	reveal(BODY, START + 3 * SETTLE, "Body", LYING)
	rig.frames(SETTLE)
	assert(model.Parent and model.PrimaryPart.CFrame.Position.X == LYING.x, "The body missed its own record")
	assert(rigs:placeOf(BODY) == LYING and #spawns == 3, "The body moved to the wrong place or spawned twice")
	rig.slots({ { slot = BODY, generation = LIFE } })
	assert(not model.Parent and #despawns == 3 and despawns[3] == spawns[3], "The body did not release once")
	rigs:destroy()
	return true, nil
end
