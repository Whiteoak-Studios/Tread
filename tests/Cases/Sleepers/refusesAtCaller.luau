--[[
    Sleepers' refusals of a slot, a place or a tick name the line that
    called the member, for each member that checks them
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local SLEEPERS: string = "src/Server/Sleepers.luau"
local BED: vector = vector.create(0, 2, 0)
local TICK: number = 100
local FREE: number = 4000 -- A slot no one holds

-- A member's call, its one statement on the line after its function opens, and the words its refusal opens with
type Row = { call: () -> (), says: string }

return function (): (boolean, string | nil)
	local unstarted: any = Environment.load(SLEEPERS)

	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Example: any = globals.require(globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local History: any = globals.require(tread.Server.History)
	local Sleepers: any = globals.require(tread.Server.Sleepers)
	local Slots: any = globals.require(tread.Server.Slots)
	local World: any = globals.require(tread.Step.World)

	local shared: any = Example.shared()
	local server: any = Example.server()
	local world: any = World.new(shared.step, shared.rates.simulation, {}, shared.water, shared.rules, true)
	Slots.start(server.slots.reserve)
	History.start(shared, server)
	Sleepers.start(shared, world)

	local sleeper: number = Sleepers.create("Sleeper", BED, 0)
	local body: number = Sleepers.create("Body", BED, 0)

	local rows: { Row } = {
		{
			call = function ()
				unstarted.sampleAt(0, TICK)
			end,
			says = "Sleepers.sampleAt ran before",
		},
		{
			call = function ()
				Sleepers.create("Sleeper", 5, 0)
			end,
			says = "Sleepers.create takes its position",
		},
		{
			call = function ()
				Sleepers.move(body, BED, 0, TICK)
			end,
			says = "Sleepers.move takes a Sleeper's slot",
		},
		{
			call = function ()
				Sleepers.move(sleeper, BED, math.huge, TICK)
			end,
			says = "Sleepers.move takes a finite yaw",
		},
		{
			call = function ()
				Sleepers.move(sleeper, BED, 0, TICK + 0.5)
			end,
			says = "Sleepers.move takes the relay tick",
		},
		{
			call = function ()
				Sleepers.sampleAt(body, TICK)
			end,
			says = "Sleepers.sampleAt takes a Sleeper's slot",
		},
		{
			call = function ()
				Sleepers.wake(sleeper, TICK + 0.5)
			end,
			says = "Sleepers.wake takes the relay tick",
		},
		{
			call = function ()
				Sleepers.remove(FREE)
			end,
			says = "Sleepers.remove takes a sleeper's or a body's slot",
		},
	}

	for _, row: Row in rows do
		local passed: boolean, message: any = pcall(row.call)
		local at: string = `{debug.info(row.call, "s")}:{debug.info(row.call, "l") + 1}: {row.says}`

		if passed then
			return false, `The call meant to open "{row.says}" was taken`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `A refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
