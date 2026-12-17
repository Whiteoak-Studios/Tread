--[[
    What the step's collision trials share: the height feet rest at on the
    fixture floor, a walk along +X, the slope face's x at a height, and the
    walker that steps a body tick by tick, with the check of its grounding
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Collide = require(ReplicatedStorage.Packages.Tread.Step.Collide)
local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Geometry = require(script.Parent.Parent.Geometry)
local Math = require(ReplicatedStorage.Packages.Tread.Step.Math)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

local SKIN: number = Constants.SKIN
local FLOOR: number = Geometry.floor

type Settings = State.Settings
type State = State.State
type World = State.World

export type Trial = {
	name: string,
	run: (world: World) -> string?, -- Why it ended away from where it should, or nil
}

local Harness = {}

Harness.resting = FLOOR + SKIN -- Feet at rest on the floor
Harness.east = vector.create(10, 0, 0) -- A walk at Frontier Zero's walk speed along +X

--[[
    Why a body ended grounded or not, where the other was expected, or nil
--]]

function Harness.grounded(state: State, want: boolean): string?
	if state.grounded == want then
		return nil
	end

	return `it ended with grounded {state.grounded}, where {want} was expected`
end

--[[
    The x at which the slope's face stands at height y
--]]

function Harness.slopeAt(y: number): number
	local foot: vector = Geometry.slopeFoot
	local normal: vector = Geometry.slopeNormal

	return foot.x + (y - foot.y) * normal.y / -normal.x
end

--[[
    Rounds a body's position and velocity to OwnerState's precisions, as
    each step ends
--]]

local function quantize(state: State)
	local at: vector = state.position
	local velocity: vector = state.velocity
	state.position = vector.create(Math.quantize(at.x), Math.quantize(at.y), Math.quantize(at.z))
	state.velocity = vector.create(
		Math.quantizeVelocity(velocity.x),
		Math.quantizeVelocity(velocity.y),
		Math.quantizeVelocity(velocity.z)
	)
end

--[[
    Steps a body for ticks, on the ground at a level velocity and in the air
    under gravity to the terminal speed, each tick quantized, and gives back
    the body its last tick ended standing on
--]]

function Harness.walk(state: State, world: World, ground: vector, ticks: number): State?
	local settings: Settings = world.settings
	local standingOn: State? = nil

	for _ = 1, ticks do
		local velocity: vector = state.velocity
		if state.grounded then
			state.velocity = vector.create(ground.x, 0, ground.z)
		else
			local falling: number = math.max(velocity.y - settings.gravity * world.delta, -settings.terminal)
			state.velocity = vector.create(velocity.x, falling, velocity.z)
		end

		standingOn = Collide.move(state, state.velocity * world.delta, world)
		quantize(state)
	end

	return standingOn
end

return Harness
