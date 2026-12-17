--[[
    The server binds each endpoint it hears at the rate its settings give,
    the per-second rate and the burst each where Volt's rate takes it
--]]

--!strict
local Environment = require("../../Environment")

local ENDPOINTS: string = "src/Server/Endpoints.luau"

-- Rates whose per-second rate and burst differ, and differ between the endpoints
local RATES: { [string]: { perSecond: number, burst: number } } = {
	move = { perSecond = 35, burst = 60 },
	view = { perSecond = 2, burst = 5 },
}

-- Each endpoint the server hears, by the rate key its settings give it under
local HEARD: { [string]: string } = { Move = "move", View = "view" }

return function (): (boolean, string | nil)
	local Endpoints: any = Environment.load(ENDPOINTS)

	local bound: { [string]: { number } } = {}
	local function listen() end

	-- What bindRates reads of the network: the endpoints it hears, and Volt's rate(name, perSecond, burst)
	local network: any = {
		events = { Move = { on = listen }, View = { on = listen } },

		rate = function (name: string, perSecond: number, burst: number)
			bound[name] = { perSecond, burst }
		end,
	}

	Endpoints.bindRates(network, { rates = RATES })

	for name: string, key: string in HEARD do
		local rate: { perSecond: number, burst: number } = RATES[key]
		local got: { number }? = bound[name]
		if not got or got[1] ~= rate.perSecond or got[2] ~= rate.burst then
			return false,
				`{name} was bound at {got and got[1]} a second with a burst of {got and got[2]}, not {rate.perSecond} and {rate.burst}`
		end
	end

	return true, nil
end
