--[[
    A jump timer the game's rules keep in the rule-state block reads the same
    in the owner's newest state and the server's on every command, through
    the replay of a state a stud aside and every state after it
--]]

--!strict
local Harness = require("../../Fixtures/Predict/Harness")

local TICKS: number = 60 -- Frames run, a command each
local LAG: number = 2 -- Commands the server's state trails the newest by
local DEPTH: number = 2 -- The queue depth each OwnerState gives, inside the band
local COOLDOWN: number = 10 -- Ticks the rules keep between two jumps
local SINCE_MOST: number = 15 -- The most the fixture game's 4-bit sinceJump holds
local PRESS_EVERY: number = 4 -- Samples from one jump press to the next
local ASIDE: vector = vector.create(1, 0, 0) -- How far aside the server's body stands on the corrected command
local CORRECTED: number = 16 -- That command, in the first jump's air, where a timer kept from before would run ahead

local EXACT: { [string]: number } = { Ground = 0, Air = 0, Swim = 0, Ladder = 0, Rider = 0, Mantle = 0 }

--[[
    A walk ahead with jump pressed over and over, the game's fields at rest
--]]

local function input(command: any, sample: number)
	command.forward = 1
	command.jump = sample % PRESS_EVERY == 0
	command.fields.slot = 0
	command.fields.shots = {}
end

--[[
    The game's rules: sinceJump counts the ticks since the last jump, up to
    what its field holds, and a jump waits until it has reached the cooldown
--]]

local function rules(step: any, allow: any): number
	local block: any = step.block
	block.sinceJump = math.min(block.sinceJump + 1, SINCE_MOST)
	allow.jump = allow.jump and block.sinceJump >= COOLDOWN

	if allow.jump and step.pressed.jump then
		block.sinceJump = 0
	end

	return math.huge
end

return function (): (boolean, string | nil)
	local rig: any = Harness.new({ rules = rules, tolerances = EXACT })
	rig.input = input
	rig.spawn()

	local timers: { [number]: number } = {} -- The owner's timer after each command, as that command was its newest
	local server: any = nil
	local before: number, after: number = 0, 0 -- Jumps the server's rules let through on each side of the correction

	for frame: number = 1, TICKS do
		rig.frames(1)

		local through: number = frame - LAG
		if through >= 1 then
			if server then
				rig.step(server, through, through)
			else
				server = rig.twin(through)
			end

			if through == CORRECTED then
				server.position += ASIDE
			end

			rig.Predict.receive(rig.owner(server, DEPTH))

			local since: number = server.block.sinceJump
			if since ~= timers[through] then
				return false,
					`After command {through} the owner's timer read {timers[through]}, and the server's {since}`
			end

			local wanted: number = through >= CORRECTED and 1 or 0
			if #rig.corrections ~= wanted then
				return false, `The state for command {through} left {#rig.corrections} corrections, not {wanted}`
			end

			if since == 0 and through < CORRECTED then
				before += 1
			elseif since == 0 then
				after += 1
			end
		end

		-- The drawn body carries the newest tick's block, whatever place it is drawn at
		timers[frame] = rig.Predict.state().block.sinceJump
	end

	if before == 0 or after == 0 then
		return false,
			`The rules let {before} jumps start before the correction and {after} after it, where each needs one`
	end

	return true, nil
end
