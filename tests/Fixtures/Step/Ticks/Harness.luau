--[[
    What every one of the step's trials runs on: the height feet rest at on
    the fixture floor, a world over a collision, and a body stepped tick by
    tick on one command
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Packages.Tread.Constants)
local Geometry = require(script.Parent.Parent.Geometry)
local Scene = require(script.Parent.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)
local Step = require(ReplicatedStorage.Packages.Tread.Step)
local World = require(ReplicatedStorage.Packages.Tread.Step.World)

local SIMULATION_RATE: number = 20 -- Frontier Zero's rates.simulation, in Hz
local SKIN: number = Constants.SKIN
local FLOOR: number = Geometry.floor
local SETTINGS = Scene.settings

type Allow = State.Allow
type Collision = State.Collision
type Command = State.Command
type RuleStep = State.RuleStep
type Rules = State.Rules
type State = State.State
type World = State.World

export type Trial = {
	name: string,
	run: (collision: Collision) -> string?, -- Why it ended away from where it should, or nil
}

local Harness = {}

Harness.resting = FLOOR + SKIN -- Feet at rest on the floor

--[[
    A rules function that refuses nothing and caps no speed
--]]

local function free(_: RuleStep, _: Allow): number
	return math.huge
end

--[[
    A server's world over a collision at Frontier Zero's simulation rate and
    waists, with a rules function of the trial's own
--]]

function Harness.newWorld(collision: Collision, rules: Rules?): World
	return World.new(SETTINGS, SIMULATION_RATE, collision, nil, rules or free, true, Scene.hitShapes)
end

--[[
    Steps a body for ticks on one command, numbered on from its own, its
    presses off after the first tick as a handler derives them, and gives
    back the speed of the last landing that counted, 0 for none
--]]

function Harness.advance(state: State, world: World, order: Command, ticks: number): number
	local landing: number = 0

	for _ = 1, ticks do
		local speed: number, _: number? = Step.advance(state, order, world)
		if speed > 0 then
			landing = speed
		end

		order.number += 1
		order.pressed.jump = false
		order.pressed.crouch = false
		order.pressed.sprint = false
		order.pressed.aim = false
	end

	return landing
end

return Harness
