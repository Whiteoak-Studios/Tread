--[[
    The reveal timing's report crosses the dev scope's wire whole: a fire
    of each kind reaches the server, the player first, with every field in
    order, each f64 to well inside a microsecond and each f32 exactly
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local STEPS: number = 8 -- Mock steps the reports get to cross, the handshake before the first included
local TOLERANCE: number = 1e-6 -- How far an f64 field may come back off
local CLOCK: number = 1.79e9 + 0.0123 -- A server clock in seconds, as GetServerTimeNow gives one, which a float32 rounds off
local FAR: number = 8000 -- Studs, inside the play bound

-- The report's fields in the event's order, which the server's listener hears after the player
local FIELDS: { string } = { "window", "kind", "slot", "sent", "arrived", "drawn", "waited", "render", "x", "z" }

-- The f64 fields, each heard to within the tolerance, where every other field is heard exactly
local WIDE: { [string]: true } = { sent = true, arrived = true, drawn = true, render = true }

type Report = { [string]: number | string }
type Heard = { from: any, values: { n: number, [number]: any } }

-- One report of each kind, Steady with 0 for arrived and waited and Undrawn with 0 for render, x and z. Each f32 is a
-- value a float32 holds exactly, and each nonzero f64 one it can't
local REPORTS: { Report } = {
	{
		window = 65535,
		kind = "Drawn",
		slot = 4095,
		sent = CLOCK + 0.034,
		arrived = CLOCK,
		drawn = CLOCK + 0.033,
		waited = 0.03125,
		render = 1999.4,
		x = FAR,
		z = -0.25,
	},
	{
		window = 1,
		kind = "Undrawn",
		slot = 0,
		sent = CLOCK + 2.001,
		arrived = CLOCK + 0.5,
		drawn = CLOCK + 2.5,
		waited = 2,
		render = 0,
		x = 0,
		z = 0,
	},
	{
		window = 2,
		kind = "Steady",
		slot = 65535,
		sent = CLOCK + 3.017,
		arrived = 0,
		drawn = CLOCK + 3.016,
		waited = 0,
		render = 63.4,
		x = 0.5 - FAR,
		z = 1023.75,
	},
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local shared: any = loaded.game:GetService("ReplicatedStorage").Shared

	local server: any = loaded.require(shared.Network.Server)
	local client: any = loaded.require(shared.Network.Client)
	local player: any = loaded.mock.players[1]

	local heard: { Heard } = {}
	server.revealDrawn.on(function (from: any, ...: any)
		table.insert(heard, { from = from, values = table.pack(...) })
	end)

	for _, report: Report in REPORTS do
		local values: { number | string } = table.create(#FIELDS)
		for position: number, field: string in FIELDS do
			values[position] = report[field]
		end

		client.revealDrawn.fire(table.unpack(values, 1, #FIELDS))
	end

	for _ = 1, STEPS do
		if #heard >= #REPORTS then
			break
		end

		loaded.mock:step()
	end

	if #heard ~= #REPORTS then
		return false, `{#REPORTS} reports reached the server as {#heard} in {STEPS} steps`
	end

	for index: number, report: Report in REPORTS do
		local got: Heard = heard[index]
		if got.from ~= player then
			return false, `Report {index}'s listener heard {got.from} first, not the player who fired it`
		elseif got.values.n ~= #FIELDS then
			return false, `Report {index} reached the server as {got.values.n} values, not {#FIELDS}`
		end

		for position: number, field: string in FIELDS do
			local sent: number | string = report[field]
			local received: any = got.values[position]

			if WIDE[field] then
				if type(received) ~= "number" or math.abs(received - (sent :: number)) > TOLERANCE then
					return false, `Report {index}'s {field} {sent} reached the server as {received}`
				end
			elseif received ~= sent then
				return false, `Report {index}'s {field} reached the server as {received}, not {sent}`
			end
		end
	end

	return true, nil
end
