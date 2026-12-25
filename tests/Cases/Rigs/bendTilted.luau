--[[
    A planted leg on a template whose rest axes are tilted off the root
    part's, under hips a pose moves and turns, gets exactly the Transforms
    the bend's float operations give in their order
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")

local CFrame: any = roblox.CFrame
local Vector3: any = roblox.Vector3

local ANIMATE: string = "src/Client/Rigs/Animate.luau"
local COMPONENTS: number = 12 -- A CFrame's place and its rotation's nine, in GetComponents' order
local PLACE: number = 3 -- The first three, which a bend's Transform leaves at 0

-- The turn every attachment of the template rests at, so each pivot's axes rest off the root part's
local TILT: any = CFrame.fromEulerAnglesYXZ(0.3, -0.45, 0.2)
local HIPS: any = CFrame.new(0.04, -0.25, 0.03) * CFrame.fromEulerAnglesYXZ(0.12, 0.2, -0.07) -- The hips' pose
local AWAY: vector = vector.create(0.1, 0.45, -0.2) -- The left target's move from its ankle's rest: right, up and ahead

-- The rig fixture's leg parts, each at its center with no turn, and the root part they hang from
local CENTERS: { [string]: any } = {
	Root = Vector3.new(0, 3, 0),
	Hips = Vector3.new(0, 2.9, 0),
	LeftThigh = Vector3.new(-0.5, 2.1, 0),
	LeftShin = Vector3.new(-0.5, 0.9, 0),
	LeftFoot = Vector3.new(-0.5, 0.15, 0),
	RightThigh = Vector3.new(0.5, 2.1, 0),
	RightShin = Vector3.new(0.5, 0.9, 0),
	RightFoot = Vector3.new(0.5, 0.15, 0),
}

-- The rig fixture's leg joints, each between two parts at its pivot
local JOINTS: { { name: string, part0: string, part1: string, pivot: any } } = {
	{ name = "Root", part0 = "Root", part1 = "Hips", pivot = Vector3.new(0, 2.9, 0) },
	{ name = "LeftHip", part0 = "Hips", part1 = "LeftThigh", pivot = Vector3.new(-0.5, 2.7, 0) },
	{ name = "LeftKnee", part0 = "LeftThigh", part1 = "LeftShin", pivot = Vector3.new(-0.5, 1.5, 0) },
	{ name = "LeftAnkle", part0 = "LeftShin", part1 = "LeftFoot", pivot = Vector3.new(-0.5, 0.3, 0) },
	{ name = "RightHip", part0 = "Hips", part1 = "RightThigh", pivot = Vector3.new(0.5, 2.7, 0) },
	{ name = "RightKnee", part0 = "RightThigh", part1 = "RightShin", pivot = Vector3.new(0.5, 1.5, 0) },
	{ name = "RightAnkle", part0 = "RightShin", part1 = "RightFoot", pivot = Vector3.new(0.5, 0.3, 0) },
}

-- Each left joint's Transform rotation in GetComponents' order, recorded from a run of the bend on this template
local EXPECTED: { [string]: { number } } = {
	LeftHip = {
		0.87569814920425415,
		0.029304787516593933,
		-0.48196908831596375,
		-0.35351449251174927,
		0.71882206201553345,
		-0.59860098361968994,
		0.32890808582305908,
		0.69457662105560303,
		0.63983058929443359,
	},
	LeftKnee = {
		0.74436122179031372,
		-0.66669154167175293,
		-0.038066789507865906,
		0.16379904747009277,
		0.12702344357967377,
		0.97828203439712524,
		-0.6473766565322876,
		-0.73443061113357544,
		0.20375463366508484,
	},
	LeftAnkle = {
		0.95677828788757324,
		0.17918489873409271,
		-0.22905942797660828,
		-0.26849439740180969,
		0.84689116477966309,
		-0.45900744199752808,
		0.11174124479293823,
		0.50066924095153809,
		0.85839653015136719,
	},
}

return function (): (boolean, string | nil)
	local Animate = Environment.load(ANIMATE)

	-- Lune's Instances keep a written Transform only to about 1e-5, so the template is stand-ins that keep each one
	local parts: { [string]: any } = {}
	for name: string in CENTERS do
		parts[name] = { Name = name }
	end

	local joints: { [string]: any } = {}
	for _, joint in JOINTS do
		joints[joint.name] = {
			Name = joint.name,
			Attachment0 = {
				Parent = parts[joint.part0],
				CFrame = CFrame.new(joint.pivot - CENTERS[joint.part0]) * TILT,
			},
			Attachment1 = {
				Parent = parts[joint.part1],
				CFrame = CFrame.new(joint.pivot - CENTERS[joint.part1]) * TILT,
			},
			Transform = CFrame.identity,
		}
	end

	local animated: any = {
		animator = { EvaluationThrottled = false },
		root = joints.Root,
		tilted = false,
		turned = false,
		planted = true,
		legs = Animate.legs(joints, Animate.places(parts.Root, joints)),
	}

	local left: any = animated.legs[1]
	left.planted = true
	left.target = left.place.rest + AWAY
	joints.Root.Transform = HIPS

	Animate.layer(animated)

	for name: string, rotation: { number } in EXPECTED do
		local components: { number } = { joints[name].Transform:GetComponents() }
		for index: number = 1, COMPONENTS do
			local expected: number = index > PLACE and rotation[index - PLACE] or 0
			if components[index] ~= expected then
				local got: string, want: string =
					string.format("%.17g", components[index]), string.format("%.17g", expected)
				return false, `{name}'s Transform component {index} came to {got}, not {want}`
			end
		end
	end

	return true, nil
end
