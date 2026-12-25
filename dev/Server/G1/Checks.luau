--[[
    G1's checks on where a body ends: a body's hull box where its feet stand,
    the probe of the first settled start's ground, and the tally of each end
    the checks found inside geometry
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Constants = require(Packages.Tread.Constants)
local Hulls = require(Packages.Tread.Step.Hulls)
local State = require(Packages.Tread.Step.State)

local Types = require(script.Parent.Parent.Config.Types.G1)

local SKIN: number = Constants.SKIN

type Settings = State.Settings
type StepState = State.State
type World = State.World

type Ends = Types.Ends
type Figures = Types.Figures
type Probe = Types.Probe

local Checks = {}

-- Ends with none checked yet
function Checks.newEnds(): Ends
	return { checked = 0, overlaps = 0, sunk = 0, deep = 0 }
end

-- A body's hull box where its feet stand, its center first
function Checks.hull(world: World, state: StepState): (vector, vector)
	local settings: Settings = world.settings
	local height: number = Hulls.height(state, settings)
	local width: number = settings.radius + settings.radius
	local feet: vector = state.position

	return vector.create(feet.x, feet.y + height / 2, feet.z), vector.create(width, height, width)
end

-- What the step's rest and the exact overlap query give at the first settled start, its hull sunk for the second
function Checks.probe(world: World, state: StepState, sink: number): Probe
	local center: vector, size: vector = Checks.hull(world, state)
	local sunk: vector = vector.create(center.x, center.y - sink, center.z)

	return {
		feet = state.position.y,
		rest = world.collision.rest(center, size),
		sees = world.collision.overlap(sunk, size),
	}
end

-- Counts an end the checks found, and the deepest under the rest height
function Checks.tally(figures: Figures, ends: Ends, overlaps: boolean, depth: number?)
	ends.checked += 1
	if overlaps then
		ends.overlaps += 1
	end

	if depth then
		ends.sunk += 1
		figures.deepest = math.max(figures.deepest, depth)

		if depth > SKIN then
			ends.deep += 1
		end
	end
end

return Checks
