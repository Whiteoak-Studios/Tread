--[[
    The trials the step's collision cases and the live scenario both run on
    the fixture geometry, each with the ending it must reach, so Lune's casts
    and the engine's answer every question alike
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Casts = require(script.Parent.Collision)
local Geometry = require(script.Parent.Geometry)
local Harness = require(script.Harness)
local Moves = require(script.Moves)
local Overlaps = require(script.Overlaps)
local Scene = require(script.Parent.Scene)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

type Collision = State.Collision
type Trial = Harness.Trial

local Walks = {}

local TRIALS: { Trial } = {}

-- Each file's trials in turn, which keeps the order they were written in
for _, trials: { Trial } in { Moves, Overlaps } do
	table.move(trials, 1, #trials, #TRIALS + 1, TRIALS)
end

-- Every trial's name, in the order the live scenario runs them
Walks.names = {} :: { string }

for _, trial: Trial in TRIALS do
	table.insert(Walks.names, trial.name)
end

--[[
    Runs one trial by name over a collision, Lune's fixture casts over the
    fixture geometry when none is given, and gives whether it ended where it
    should, with the reason when it did not
--]]

function Walks.run(name: string, collision: Collision?): (boolean, string | nil)
	for _, trial: Trial in TRIALS do
		if trial.name == name then
			local failure: string? = trial.run(Scene.world(collision or Casts(Geometry.parts)))
			if failure then
				return false, `{name}: {failure}`
			end

			return true, nil
		end
	end

	return false, `no trial is named {name}`
end

return Walks
