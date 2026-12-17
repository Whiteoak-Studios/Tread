--[[
    A bot counts from each freeze's end, and from a stall's, the ticks until
    the server's body of it next moves on a command of its own, a stand-in's
    move left out, keeping the worst, and its group line reads the figures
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

-- Where the scripted body stands along X after each tick, and the ticks the server stood in for its command on
type Script = { x: (tick: number) -> number, standIns: { number } }

-- After the first freeze its body stands still, moves once on a stand-in on tick 15 and on its own command on 18,
-- 7 ticks after the end, and after the second it moves on its own on 33, 2 ticks after
local FROZEN: Script = {
	x = function (tick: number): number
		if tick <= 3 then
			return tick
		elseif tick <= 14 then
			return 3
		elseif tick <= 17 then
			return 4
		elseif tick <= 23 then
			return tick - 13
		elseif tick <= 32 then
			return 10
		end

		return tick - 22
	end,

	standIns = { 15 },
}

--[[
    The bot's measure after the ticks run, its body scripted, with any stall
    called after its tick
--]]

local function run(harness: Harness.Loaded, faults: any, script: Script, stalls: { number }): any
	local side: Harness.Side = Harness.side()
	local body: any = harness.State.new()
	local bot: any = harness.Bot.new(side.network, harness.context, function () end, faults, SEED, body)

	for tick: number = 1, TICKS do
		body.position = vector.create(script.x(tick), 0, 0)
		if table.find(script.standIns, tick) then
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

	-- 1) Two freezes: 7 ticks from the first's end to a move on its own command, the stand-in's move before it left
	-- out, and 2 from the second's, the worst 7
	local cheat: any = { kind = "freeze", every = EVERY, phase = PHASE, lengths = { FREEZE }, ahead = { 1 } }
	local frozen: any = run(harness, { lag = 0, loss = 0, cheat = cheat }, FROZEN, {})
	local freezes: string, stalls: string = shown(frozen.freeze), shown(frozen.stall)
	if freezes ~= "2 ended, 2 recovered, the worst 7" or stalls ~= "0 ended, 0 recovered, the worst 0" then
		return false, `A bot frozen twice read freeze {freezes} and stall {stalls}`
	end

	-- 2) A stall on tick 10, its body still on 11 and moving on its own command on 12: 2 ticks
	local walking: Script = {
		x = function (tick: number): number
			return tick <= 11 and math.min(tick, STALLED) or tick
		end,

		standIns = {},
	}

	local stalled: any = run(harness, nil, walking, { STALLED })
	if shown(stalled.stall) ~= "1 ended, 1 recovered, the worst 2" then
		return false, `A bot moving 2 ticks after a stall read {shown(stalled.stall)}`
	end

	-- 3) One whose body never moves again after the stall saw one end and recovered from none
	local still: Script = {
		x = function (tick: number): number
			return math.min(tick, STALLED)
		end,

		standIns = {},
	}

	local stood: any = run(harness, nil, still, { STALLED })
	if shown(stood.stall) ~= "1 ended, 0 recovered, the worst 0" then
		return false, `A bot whose body stood still after a stall read {shown(stood.stall)}`
	end

	-- 4) The group line's figures, the worst beside 1 s in ticks
	local Run: any = Window.run()
	local line: string = Run.recovery("freeze", frozen.freeze, RATE)
	local due: string =
		"2 freeze ends, 2 recovered, the slowest moving on its own command 7 ticks after its end, 1 s being 20 ticks"
	if line ~= due then
		return false, `The group line's freeze figures read:\n{line}\nnot:\n{due}`
	end

	return true, nil
end
