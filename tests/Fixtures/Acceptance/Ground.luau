--[[
    What the acceptance cases of the owner's prediction share: the prediction
    rig with every tolerance at 0, and a frame that hands the owner the
    server's state from two commands back
--]]

--!strict
local Harness = require("../Predict/Harness")

local LAG: number = 2 -- Commands the server's state trails the newest by
local DEPTH: number = 2 -- The queue depth each OwnerState gives, inside the band
local EXACT: { [string]: number } = { Ground = 0, Air = 0, Swim = 0, Ladder = 0, Rider = 0, Mantle = 0 }

type Rig = { [string]: any }

local Ground = {}

--[[
    A rig with its body spawned, which the least difference from a server's
    state corrects. Input fills each command, the game's own fields at rest
--]]

function Ground.new(options: Harness.Options, input: (command: any) -> ()): Rig
	options.tolerances = EXACT

	local rig: Rig = Harness.new(options)
	rig.states = {} :: { any } -- The server's state after each command, by its number

	rig.input = function (command: any)
		command.fields.slot = 0
		command.fields.shots = {}
		input(command)
	end

	rig.spawn()

	return rig
end

--[[
    Runs one frame, which makes one command, and hands the owner the
    server's state from two commands back. Gives the server's state after
    the new command, and why the owner was corrected, nil when it wasn't
--]]

function Ground.frame(rig: Rig): (any, string?)
	rig.frames(1)

	local states: { any } = rig.states
	local server: any = rig.twin(#states + 1)
	table.insert(states, server)

	local late: any = states[#states - LAG]
	if late then
		rig.Predict.receive(rig.owner(late, DEPTH))
	end

	if #rig.corrections > 0 then
		local size: number = rig.corrections[1].size
		return server, `the state for command {late.command}, in {late.mode}, corrected the owner by {size} studs`
	end

	return server, nil
end

return Ground
