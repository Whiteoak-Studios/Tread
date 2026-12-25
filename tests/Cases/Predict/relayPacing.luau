--[[
    A minute of the client's relay clock at four simulation and relay
    rates. Holding commands isolates the timing of acknowledgment-only
    Moves, with no transport or wall clock
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local SECONDS: number = 60

type Rates = { simulation: number, relay: number, exact: boolean }

local RATES: { Rates } = {
	{ simulation = 20, relay = 20, exact = true },
	{ simulation = 30, relay = 20, exact = false },
	{ simulation = 30, relay = 30, exact = true },
	{ simulation = 60, relay = 30, exact = true },
}

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Store: any = globals.require(tread.Client.Predict.Store)
	local Move: any = globals.require(tread.Codec.Move)
	local Commands: any = globals.require(tread.Client.Predict.Commands)
	local encoded: number = 0
	local sent: number = 0
	local carried: number = 0

	Move.encode = function (_: any, _: any, count: number)
		encoded += 1
		carried += count
	end

	for _, rates: Rates in RATES do
		local simulation: number, relay: number = rates.simulation, rates.relay
		local label: string = `{simulation}/{relay}`
		local ticks: number = simulation * SECONDS
		Store.hold, Store.relayDue, Store.fresh = ticks, 0, 0
		sent, encoded, carried = 0, 0, 0

		local run: any = {
			share = relay / simulation,
			settings = {
				delay = function (): number
					return 0
				end,
			},
			acknowledged = function (): (number, number)
				return 0, 0
			end,
			send = function ()
				sent += 1
			end,
		}

		for tick: number = 1, ticks do
			local before: number = sent
			Commands.tick(run)
			if encoded ~= sent or carried ~= 0 or sent > before + 1 then
				return false, `{label} tick {tick} gave {encoded} encodes, {sent} sends and {carried} commands`
			end

			-- Check every prefix against the server's unwrapped phase. Repeated additions of two thirds may defer
			-- a send by one tick. Exact agreement also passes, with no particular late edge required
			local due: number = math.floor(tick * relay / simulation)
			local least: number = rates.exact and due or math.floor((tick - 1) * relay / simulation)
			if sent < least or sent > due then
				return false, `{label} tick {tick} had {sent} sends for {due} relay opportunities`
			end
		end
	end

	return true, nil
end
