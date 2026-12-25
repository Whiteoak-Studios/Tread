--[[
    With the simulation at twice the relay's rate the ahead limit, the
    stand-ins and the queue-wait cap still count simulation ticks: each
    keeps the last tick inside its count and refuses the next one
--]]

--!strict
local Environment = require("../../Environment")
local Game = require("../../Fixtures/Codec/Game")
local Intake = require("../../Fixtures/Commands/Intake")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local BOT_RTT: number = 0.1 -- Seconds the bot's connection reports
local START: number = 100 -- The tick stepped when the commands arrive
local FRESH: number = 2 -- Commands a client makes a relay tick at these rates
local REPEATS: number = 2 -- Older ones each Move carries again
local CLOSE: number = 1e-9 -- How near a wait in ticks must be

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local server: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Server
	local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local Commands: any = globals.require(server.Commands)
	local Connections: any = globals.require(server.Connections)

	local shared: any = Example.shared()
	shared.rates.simulation = FRESH * shared.rates.relay
	shared.fields = Game.fields

	-- The fixture starts Commands at one rate for both, so these stand in its place and hear their own reports
	local rig: Intake.Intake = Intake.new()
	Commands.start(shared, rig.layout)
	Connections.start(Example.server().rewind.rttSmoothing, { rtt = BOT_RTT })
	globals.require(server.Reports).connect(function (player: any, kind: string, measurement: number | string)
		table.insert(rig.heard, { player = player, kind = kind, measurement = measurement })
	end)

	rig.Commands = Commands
	rig.connection = Connections.add(rig.bot)

	local now: number = 0 -- Seconds on the clock Commands is handed
	Commands.setClock(function (): number
		return now
	end)

	-- What a tick runs, taken when the simulation rate brings it round
	local function takeAt(tick: number): (any, boolean, number)
		now = tick / shared.rates.simulation

		return rig:take(tick)
	end

	-- A Move of walking commands numbered down from newest
	local function send(newest: number, count: number)
		local commands: { any } = rig:commands(newest, count)
		for _, command: any in commands do
			command.forward = 1
		end

		rig:send(commands)
	end

	local ahead: number = shared.ticks.ahead
	takeAt(START)
	send(START + ahead + 1, FRESH + REPEATS)
	send(START + FRESH, FRESH)

	-- The furthest is one tick past the limit, and every other tick up to it has its command
	local dropped: { number | string } = rig:reported("ahead")
	local depth: number = Commands.depth(rig.connection)
	if #dropped ~= 1 or dropped[1] ~= ahead + 1 then
		return false, `The command {ahead + 1} ticks ahead gave {#dropped} ahead reports, the first {dropped[1]}`
	elseif depth ~= ahead then
		return false, `{depth} commands wait, not the {ahead} up to the ahead limit`
	end

	-- Each waited the ticks from its arrival to its own, and no more of them count than the cap
	for wait: number = 1, ahead do
		local command: any, standIn: boolean, waited: number = takeAt(START + wait)
		local counted: number = math.min(wait, shared.ticks.queueWait)
		if standIn or command.number ~= START + wait then
			return false, `Tick {START + wait}, {wait} ahead when its command arrived, did not run it`
		elseif math.abs(waited - counted) > CLOSE then
			return false, `The command that waited {wait} simulation ticks counted {waited}, not {counted}`
		end
	end

	-- The dropped command's tick is the first with none, so stand-ins walk on from it for their ticks and then stop
	for run: number = 1, shared.ticks.standIn + 1 do
		local command: any, standIn: boolean = takeAt(START + ahead + run)
		local forward: number = run <= shared.ticks.standIn and 1 or 0
		if not standIn then
			return false, `Tick {START + ahead + run} ran a command, where the ahead limit dropped it`
		elseif command.forward ~= forward then
			return false, `Stand-in {run} in a row moved ahead by {command.forward}, not {forward}`
		end
	end

	return true, nil
end
