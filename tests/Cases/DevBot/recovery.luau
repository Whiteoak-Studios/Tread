--[[
    A bot counts from each freeze's end, and from a stall's, the ticks until
    the server next steps its body on a command of its own, moved or not and
    never a stand-in, keeping the worst, and its group line reads the figures
--]]

--!strict
local Harness = require("../../Fixtures/DevBot/Harness")
local Window = require("../../Fixtures/DevStep/Window")

local SEED: number = 1
local EVERY: number = 20
local PHASE: number = 3 -- Freezes from ticks 3 and 23, which end on ticks 11 and 31
local FREEZE: number = 8
local TICKS: number = 45
local STALLED: number = 10 -- The tick the stall holds the server still on
local RATE: number = 20 -- Ticks a second, the simulation's in the dev place
local STRIDE: vector = vector.create(1, 0, 0) -- How far a stand-in moves the body

-- The ticks the server stood in for the bot's command on: after the first freeze its own runs again on tick 18, 7 ticks
-- after the end, and after the second on 33, 2 ticks after
local FROZEN: { number } = { 12, 13, 14, 15, 16, 17, 32 }

--[[
    The bot's measure after the ticks run, any stall called after its tick.
    Its body moves on each stand-in and stands still on its own commands, as
    one pushing at a wall does, so a wait that reads the body's motion ends
    on the wrong tick or never
--]]

local function run(harness: Harness.Loaded, faults: any, standIns: { number }, stalls: { number }): any
	local side: Harness.Side = Harness.side()
	local body: any = harness.State.new()
	local bot: any = harness.Bot.new(side.network, harness.context, function () end, faults, SEED, body)

	for tick: number = 1, TICKS do
		if table.find(standIns, tick) then
			body.position += STRIDE
			bot:stoodIn()
		end

		bot:tick(tick)

		if table.find(stalls, tick) then
			bot:stalled(tick)
		end
	end

	bot:destroy()

	return bot:measure()
end

--[[
    A recovery's figures in one line
--]]

local function shown(recovery: any): string
	return `{recovery.ended} ended, {recovery.recovered} recovered, the worst {recovery.worst}`
end

return function (): (boolean, string | nil)
	local harness: Harness.Loaded = Harness.load()

	-- 1) Two freezes: 7 ticks from the first's end to its own command, the stand-ins before it left out, and 2 from the
	-- second's, the worst 7
	local cheat: any = { kind = "freeze", every = EVERY, phase = PHASE, lengths = { FREEZE }, ahead = { 1 } }
	local frozen: any = run(harness, { lag = 0, loss = 0, cheat = cheat }, FROZEN, {})
	local freezes: string, stalls: string = shown(frozen.freeze), shown(frozen.stall)
	if freezes ~= "2 ended, 2 recovered, the worst 7" or stalls ~= "0 ended, 0 recovered, the worst 0" then
		return false, `A bot frozen twice read freeze {freezes} and stall {stalls}`
	end

	-- 2) A stall on tick 10, a stand-in on 11 and its own command on 12: 2 ticks
	local stalled: any = run(harness, nil, { STALLED + 1 }, { STALLED })
	if shown(stalled.stall) ~= "1 ended, 1 recovered, the worst 2" then
		return false, `A bot back on its own command 2 ticks after a stall read {shown(stalled.stall)}`
	end

	-- 3) One whose own command never runs again after the stall saw one end and recovered from none
	local after: { number } = {}
	for tick: number = STALLED + 1, TICKS do
		table.insert(after, tick)
	end

	local stood: any = run(harness, nil, after, { STALLED })
	if shown(stood.stall) ~= "1 ended, 0 recovered, the worst 0" then
		return false, `A bot stood in for on every tick after a stall read {shown(stood.stall)}`
	end

	-- 4) The group line's figures, the worst beside 1 s in ticks
	local Run: any = Window.run()
	local line: string = Run.recovery("freeze", frozen.freeze, RATE)
	local due: string =
		"2 freeze ends, 2 recovered, the slowest back on its own command 7 ticks after its end, 1 s being 20 ticks"
	if line ~= due then
		return false, `The group line's freeze figures read:\n{line}\nnot:\n{due}`
	end

	return true, nil
end
