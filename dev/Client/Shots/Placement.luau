--[[
    A drawn target's hit shapes placed for the shooter's own view: its posed
    posture at the feet and aim pitch a test gives, crossed to Vector3 for
    the capsule test
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Engine = require(Packages.Tread.Step.Engine)
local Shapes = require(Packages.Tread.Step.Shapes)
local State = require(Packages.Tread.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Config.Types.Shots)

type Crossed = Types.Crossed
type Placed = Shapes.Placed
type Posture = State.Posture
type Slot = Tread.Slot

local Postures: { [Posture]: Shapes.Shapes } = Store.postures
local Placings: { [Posture]: Placed } = Store.placings
local Crossings: { [Posture]: Crossed } = Store.crossings

local Pose: State.State = Store.pose

local Placement = {}

-- A placed shape's points crossed to Vector3, into a shape of the same zone
local function cross(shape: Shapes.Shape, into: Tread.Shape)
	into.from = Engine.toVector3(shape.from)
	into.to = Engine.toVector3(shape.to)
	into.radius = shape.radius
end

--[[
    Places a target's posed state's shapes, its feet moved back to a
    segment's time, at the aim pitch it is drawn with, and gives them crossed

    @ pitch | the aim pitch Interpolate.pose gave with Pose, radians, up positive
--]]

function Placement.placed(slot: Slot, feet: vector, pitch: number): Crossed
	local posture: Posture = Shapes.posture(Pose.posture, Pose.mode, slot.kind == "Sleeper")
	local placing: Placed = Placings[posture]
	local crossing: Crossed = Crossings[posture]
	Shapes.place(Postures[posture], placing, feet, Pose.facing, Pose.lean, pitch)

	cross(placing.body, crossing.body)
	for name: string, shape: Shapes.Shape in placing.zones do
		cross(shape, crossing.zones[name])
	end

	return crossing
end

return Placement
