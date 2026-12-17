--[[
    The ghosts' boxes: each slot's ghost made, placed every frame at the
    server's feet carried on to now in the drawn pose's hull, and destroyed
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Hulls = require(Packages.Tread.Step.Hulls)
local State = require(Packages.Tread.Step.State)

-- Requiring it finds the module Tread's client already started, as the hitboxes do
local Interpolate = require(Packages.Tread.Client.Interpolate)

local GhostConfig = require(script.Parent.Parent.Config).ghost
local Shared = require(ReplicatedStorage.Shared.Dev.Config)
local Store = require(script.Parent.Store)

local LINGER: number = GhostConfig.linger
local COLOR: Color3 = GhostConfig.color
local TRANSPARENCY: number = GhostConfig.transparency
local ANCHOR_SIZE: Vector3 = GhostConfig.anchorSize
local STEP: Settings = Shared.step -- The hull every box takes
local WIDTH: number = STEP.radius + STEP.radius -- Studs across a box

type Answer = Store.Answer
type Settings = State.Settings
type Slot = Tread.Slot
type StepState = State.State
type Visual = Store.Visual

local Rigged: { [number]: Slot } = Store.rigged
local Answers: { [number]: Answer } = Store.answers
local Visuals: { [number]: Visual } = Store.visuals
local Pose: StepState = Store.pose

local Boxes = {}

-- A slot's ghost made, an invisible part nothing collides with, casts against or touches, and its box drawn over walls
local function build(slot: number, drawn: Folder): Visual
	local anchor: Part = Instance.new("Part")
	anchor.Name = `{slot}`
	anchor.Size = ANCHOR_SIZE
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Parent = drawn

	local box: BoxHandleAdornment = Instance.new("BoxHandleAdornment")
	box.Adornee = anchor
	box.AlwaysOnTop = true
	box.AdornCullingMode = Enum.AdornCullingMode.Never
	box.Color3 = COLOR
	box.Transparency = TRANSPARENCY
	box.Parent = anchor

	local visual: Visual = { anchor = anchor, box = box }
	Visuals[slot] = visual

	return visual
end

-- A slot's answer forgotten and its ghost destroyed
local function drop(slot: number)
	Answers[slot] = nil

	local visual: Visual? = Visuals[slot]
	if visual then
		Visuals[slot] = nil
		visual.anchor:Destroy()
	end
end

--[[
    Places the ghost of each slot drawn off any platform that the newest
    message named, while that message is younger than LINGER: the hull of
    the drawn pose's posture, standing on the server's feet carried on by
    the velocity to now, turned by the drawn facing. Every other answer goes
    with its ghost. Gives the ghost nearest the crosshair by the angle off
    the look, its speed and the gap from its drawn feet, nil for none
--]]

function Boxes.draw(drawn: Folder, now: number, eye: vector, look: vector): (number?, number, number)
	local nearest: number? = nil
	local closest: number = -math.huge -- The nearest one's cosine off the look
	local speed: number = 0
	local gap: number = 0

	for slot: number, answer: Answer in Answers do
		local shown: boolean = Rigged[slot] ~= nil and answer.message == Store.messages and now - answer.heard < LINGER
		if shown then
			local posed: boolean = Interpolate.pose(slot, Pose)
			shown = posed and Pose.platform == 0
		end

		if not shown then
			drop(slot)
			continue
		end

		local at: vector = answer.feet + answer.velocity * (now - answer.stamp)
		local height: number = Hulls.height(Pose, STEP)
		local visual: Visual = Visuals[slot] or build(slot, drawn)
		visual.anchor.CFrame = CFrame.new(at.x, at.y + height / 2, at.z) * CFrame.Angles(0, Pose.facing, 0)
		visual.box.Size = Vector3.new(WIDTH, height, WIDTH)

		local toward: vector = Pose.position + vector.create(0, height / 2, 0) - eye
		local distance: number = vector.magnitude(toward)
		local cosine: number = distance > 0 and vector.dot(toward, look) / distance or 1
		if cosine > closest then
			closest = cosine
			nearest = slot
			speed = vector.magnitude(answer.velocity)
			gap = vector.magnitude(Pose.position - at)
		end
	end

	return nearest, speed, gap
end

return Boxes
