--[[
    Under the shared table's hitShapes.bend the hitboxes draw a character
    aiming past it with its hit shapes at the limit, as the server tests it
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local Kit = require("../../Fixtures/Exploits/Kit")

local DRAWN: string = "Hitboxes" -- The Workspace folder the hitboxes draw in
local OWN: number = 9
local AIMING: number = 20
local GENERATION: number = 1
local TICK: number = 50
local OWNER_TICK: number = 100
local FRAMES: number = 6
local FEET: vector = vector.create(0, 50, 0)
local AT: vector = vector.create(12, 3, -40)
local BEND: number = 40 -- Degrees
local STEEP: number = -80 -- Degrees the NPC aims, down past the limit
local CLOSE: number = 1e-3

return function (): (boolean, string | nil)
	local rig: any = Handle.new({ start = false })
	rig.shared.hitShapes.bend = BEND
	rig.start()

	local mounted: Kit.Mounted = Kit.mount(rig)
	local Shapes: any = rig.globals.require(rig.tread.Step.Shapes)
	local switch: (on: boolean) -> () =
		mounted.require(mounted.exploits.Hitboxes).start({ client = rig.handle, shared = rig.shared })

	rig.handshake()
	rig.own(OWN, GENERATION)
	rig.owner(rig.body(FEET, 0, OWNER_TICK))
	rig.slots({ { slot = AIMING, generation = GENERATION, rig = "A" } })
	switch(true)

	for tick: number = TICK, TICK + FRAMES do
		rig.relay({
			tick = tick,
			reveals = tick == TICK and { { slot = AIMING, generation = GENERATION, kind = "Npc" } } or {},
			records = { { slot = AIMING, generation = GENERATION, position = AT, yaw = 0, pitch = math.rad(STEEP) } },
		})
		rig.frames(1)
	end
	rig.frames(FRAMES)

	local state: any = rig.handle._states[AIMING]
	local given: any = rig.shared.hitShapes.Stand
	local want: any = Shapes.cross(given)
	Shapes.place(Shapes.cross(given), want, state.position, state.facing, state.lean, -math.rad(BEND))

	local drawn: any = rig.globals.game:GetService("Workspace"):FindFirstChild(DRAWN)
	local anchor: any = drawn and drawn:FindFirstChild(`{AIMING}`)
	if not anchor then
		return false, "The aiming NPC's hitboxes were never drawn"
	end

	local at: any = anchor.headTo.CFrame.Position
	local head: vector = vector.create(at.X, at.Y, at.Z)
	if vector.magnitude(head - want.zones.head.to) > CLOSE then
		return false,
			`Aiming {STEEP}° under a {BEND}° limit, the head's top was drawn at {head}, not {want.zones.head.to}`
	end

	switch(false)

	return true, nil
end
