--[[
    Both drawn rigs retain the clip's moving idle keys on a level floor,
    including the resting skin and remote rounding. The aim still turns
    the waist. A still rig samples that floor just once
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local TurnRig = require("../../Trials/TurnRig")

local CFrame: any = roblox.CFrame
local COLLISION: string = "tests/Fixtures/Step/Collision.luau"
local SLOT: number = 5
local FADE: number = 0.10
local DT: number = 1 / 60
local FRAMES: number = 30
local MARK: number = 0.01 -- Radians per joint, with a smaller change each frame
local PITCH: number = 0.2 -- Radians
local FLOOR: { [string]: any } = {
	name = "Floor",
	center = vector.create(0, -0.5, 0),
	size = vector.create(20, 1, 20),
	tilt = 0,
}

-- Stand in for an Animator that writes a new pose before every layer
local function mark(entry: any, frame: number): { [string]: any }
	local pose: { [string]: any } = {}
	local index: number = 0
	for name: string, joint: any in entry.joints do
		index += 1
		joint.Transform = CFrame.Angles(MARK * index, -MARK * frame, 0)
		pose[name] = joint.Transform
	end
	return pose
end

local function check(entry: any, pose: { [string]: any }, pitch: boolean)
	for name: string, joint: any in entry.joints do
		local changed: boolean = joint.Transform ~= pose[name]
		assert(changed == (pitch and name == "Waist"), `Unexpected idle transform on {name}`)
	end
	assert(entry.animated.level, "The level floor left a leg solve active")
	assert(entry.animated.playing == entry.animated.tracks.idle, "The rig left its idle track")
end

return function (): (boolean, string | nil)
	local test: any = TurnRig.new(nil)
	local rigs: any = test.rigs
	test.settings.smoothing = { idleFeet = FADE }
	local Collision = Environment.load(COLLISION)
	local floor: any = Collision({ FLOOR })
	local rays: number = 0
	rigs._collision = {
		ray = function (origin: vector, direction: vector): any
			rays += 1
			return floor.ray(origin, direction)
		end,
	}

	local state: any = test.checkout(SLOT, true)
	local world: any = rigs._slots[SLOT]
	local copy: any = rigs._copy
	local constants: any = test.Constants
	local gaps: { number } = { 0, constants.SKIN, constants.SKINS + constants.RECORD_HEIGHT_QUANTUM / 3 }
	for index: number, gap: number in gaps do
		state.position = vector.create(0, gap, 0)
		for frame: number = 1, FRAMES do
			local looking: boolean = frame > FRAMES / 2
			rigs:pose(SLOT, state, 1, looking and PITCH or 0)
			rigs:frame()
			local a: any = mark(world, frame)
			local b: any = mark(copy, frame)
			rigs:_layer(DT)
			check(world, a, looking)
			check(copy, b, false)
			assert(rays == 4 * index, "Expected one pair of rays per moved rig")
		end
	end
	rigs:destroy()

	-- An omitted setting still plants both feet even on an exactly level floor
	local old: any = TurnRig.new(nil)
	old.rigs._collision = floor
	local still: any = old.checkout(SLOT)
	old.frame(SLOT, still, 0)
	local entry: any = old.rigs._slots[SLOT]
	local before: any = mark(entry, 1)
	old.rigs:_layer(DT)
	local changes: number = 0
	for name: string, joint: any in entry.joints do
		if joint.Transform ~= before[name] then
			changes += 1
		end
	end
	assert(changes == 6, "The original all-contact solve should replace six leg keys")
	old.rigs:destroy()
	return true, nil
end
