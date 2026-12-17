--[[
    The trials the step's cases and its live scenario both run through
    Step.advance and Eye.clear on the fixture geometry and its ceiling, each
    from a fixed state with fixed commands and the ending it must reach
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bodies = require(script.Bodies)
local Casts = require(script.Parent.Collision)
local Ceiling = require(script.Parent.Ceiling)
local Harness = require(script.Harness)
local Moves = require(script.Moves)
local Postures = require(script.Postures)
local Refusals = require(script.Refusals)
local Rules = require(script.Rules)
local State = require(ReplicatedStorage.Packages.Tread.Step.State)

type Collision = State.Collision
type Trial = Harness.Trial

local Ticks = {}

local TRIALS: { Trial } = {}

-- Each file's trials in turn, which keeps the order they were written in
for _, trials: { Trial } in { Moves, Postures, Rules, Bodies, Refusals } do
	table.move(trials, 1, #trials, #TRIALS + 1, TRIALS)
end

-- Every trial's name, in the order the live scenario runs them
Ticks.names = {} :: { string }

for _, trial: Trial in TRIALS do
	table.insert(Ticks.names, trial.name)
end

--[[
    Runs one trial by name over a collision, Lune's fixture casts over the
    fixture geometry and its ceiling when none is given, and gives whether
    it ended where it should, with the reason when it did not
--]]

function Ticks.run(name: string, collision: Collision?): (boolean, string | nil)
	for _, trial: Trial in TRIALS do
		if trial.name == name then
			local failure: string? = trial.run(collision or Casts(Ceiling.parts))
			if failure then
				return false, `{name}: {failure}`
			end

			return true, nil
		end
	end

	return false, `no trial is named {name}`
end

return Ticks
