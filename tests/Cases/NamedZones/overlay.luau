--[[
    A drawing places each capsule under its own name, even when the hand
    points follow the upper chain. Hiding it hides all the adornments.
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")
local Harness = require("../../Fixtures/DevShared/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")
local ZoneReads = require("../../Trials/ZoneReads")
local follow = require("../../Trials/ZoneHands")
local Zones = require("../../Trials/Zones")

local CLOSE: number = 0.0001
local SLOT: number = 23
local POSTURES: { string } = { "Stand", "Crouch", "Downed" }
local STEEP: number = math.rad(-80)
local LEAN: number = 20
local FEET: vector = vector.create(22, 15, -40)

local function check(arm: any)
	local rig: any = Handle.new({ start = false })
	rig.shared.hitShapes = arm
	rig.start()
	local shapes: any = rig.globals.require(rig.tread.Step.Shapes)
	local ordinary: any = shapes.place
	local engine: any = rig.globals.require(rig.tread.Step.Engine)
	ZoneReads.attach(shapes)
	local mounted: Kit.Mounted = Kit.mount(rig)
	local hitboxes: any = mounted.exploits.Hitboxes
	local switch: (boolean) -> () = mounted.require(hitboxes).start({ client = rig.handle, shared = rig.shared })
	local drawing: any = mounted.require(hitboxes.Drawing)
	local state: any = rig.State.new()
	state.position, state.lean = FEET, LEAN
	local folder: any = rig.globals.game:GetService("Workspace")
	local world: any = { settings = rig.shared.step }

	for _, name: string in POSTURES do
		state.posture = name
		local wanted: any = shapes.cross(arm[name])
		follow(ordinary, shapes.cross(arm[name], arm.bend), wanted, FEET, 0, LEAN, STEEP)
		drawing.show(SLOT, state, STEEP, false, folder, world)
		local visual: any = drawing.visuals[SLOT]
		for zone: string, shape: any in wanted.zones do
			local drawn: any = visual.zones[zone]
			assert(drawn and drawn.shaft.Visible and drawn.from.Visible and drawn.to.Visible, `Missing {zone}`)
			assert(
				(drawn.from.CFrame.Position - engine.toVector3(shape.from)).Magnitude < CLOSE,
				`Misplaced {zone} start`
			)
			assert((drawn.to.CFrame.Position - engine.toVector3(shape.to)).Magnitude < CLOSE, `Misplaced {zone} end`)
			assert(math.abs(drawn.shaft.Radius - shape.radius) < CLOSE, `Incorrect {zone} radius`)
		end
	end
	drawing.show(SLOT, nil, 0, false, folder, world)
	local anchor: any = drawing.visuals[SLOT].anchor
	for _, child: any in anchor:GetChildren() do
		assert(not child.Visible, `A hidden slot kept {child.Name}`)
	end
	anchor:Destroy()
	switch(false)
end

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	for _, allowance: number in { Zones.narrow, Zones.wide } do
		check(ZoneReads.attached(control, allowance))
	end

	return true, nil
end
