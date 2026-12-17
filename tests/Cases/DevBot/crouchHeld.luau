--[[
    A crouched bot losing its Moves counts the ticks the server's body of it
    stood on a command of its own that held crouch, those before its first
    crouch left out, and none for a body that crouched through its losses
--]]

--!strict
local Harness = require("../../Fixtures/DevBot/Harness")

local SEED: number = 1
local TICKS: number = 40
local EVERY: number = 10
local PHASE: number = 3
local DROPS: number = 4 -- Moves lost in a row, from ticks 3, 13, 23 and 33
local OWNED: number = 4 -- The tick its first OwnerState comes before, so its commands until then rest
local STOOD: { number } = { 23, 24, 25 } -- The ticks the scripted body stands, inside a loss
local WRAP: number = 2 ^ 16 -- A command number is a u16

--[[
    The ticks a crouched bot counted uncrouched, its body standing before its
    first crouch arrives and on those given
--]]

local function uncrouched(harness: Harness.Loaded, stood: { number }): number
	local side: Harness.Side = Harness.side()
	local body: any = harness.State.new()
	local lead: number = harness.context.lead
	local cheat: any = { kind = "crouchLoss", every = EVERY, phase = PHASE, lengths = { DROPS }, ahead = { 1 } }
	local faults: any = { lag = 0, loss = 0, cheat = cheat }

	-- Steers forward, holding crouch on every command
	local bot: any = harness.Bot.new(side.network, harness.context, function (command: any)
		command.crouch = true
		command.forward = 1
	end, faults, SEED, body)

	for tick: number = 1, TICKS do
		if tick == OWNED then
			side.listeners.Owner(buffer.create(1))
		end

		-- The server ran the command numbered for the tick, made lead ticks before or stood in for, and its body
		-- crouched from the first that held crouch but on the ticks given
		body.command = tick % WRAP
		local crouching: boolean = tick >= OWNED + lead and not table.find(stood, tick)
		body.posture = crouching and "Crouch" or "Stand"

		bot:tick(tick)
	end

	bot:destroy()

	return bot:measure().uncrouched
end

return function (): (boolean, string | nil)
	local harness: Harness.Loaded = Harness.load()

	-- 1) Standing for 3 ticks of a held crouch counts 3, the ticks before its first crouch none
	local stood: number = uncrouched(harness, STOOD)
	if stood ~= #STOOD then
		return false, `A body standing {#STOOD} ticks through a held crouch counted {stood}`
	end

	-- 2) A body crouched through every command that held crouch counts none
	local held: number = uncrouched(harness, {})
	if held ~= 0 then
		return false, `A body crouched through its held crouch counted {held} ticks uncrouched`
	end

	return true, nil
end
