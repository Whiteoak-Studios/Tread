--[[
    An interval broken by a missing, invalid or reset counter or a stopped
    clock gives no rate. A fresh interval gives all four rates again
--]]

--!strict
local Environment = require("../../Environment")

local TRAFFIC: string = "src/Client/Traffic.luau"
local GOOD: { [string]: number } = { packetsIn = 10, packetsOut = 20, bytesIn = 100, bytesOut = 200 }

return function (): (boolean, string | nil)
	local now: number = 0
	local function clock(): number
		return now
	end

	local Traffic: any = Environment.load(TRAFFIC, nil, { globals = { os = { clock = clock } } })
	local counts: any = table.clone(GOOD)
	local broken: boolean = false
	local read: any = Traffic.reader(function (player: any): any
		if broken or player ~= nil then
			error("No counters")
		end

		return counts
	end)

	local function status(want: string): boolean
		local rates: any, reason: string? = read()

		return rates == nil and reason == want
	end

	if not status("sampling") or not status("sampling") then
		return false, "The first call or a second at the same time gave a rate"
	end

	for key: string, value: number in GOOD do
		now += 1
		counts[key] = value - 1
		if not status("sampling") then
			return false, `A reset of {key} left the old interval open`
		end

		now += 1
		counts[key] = value
		if not read() then
			return false, `A reset of {key} missed the next complete interval`
		end
	end

	for _, bad: any in { {}, false, "invalid" } do
		now += 1
		counts = bad
		if not status("unavailable") then
			return false, "Missing or invalid counters looked available"
		end

		now += 1
		counts = table.clone(GOOD)
		if not status("sampling") then
			return false, "An interval spanned missing counters"
		end
	end

	for _, invalid: number in { math.huge, 0 / 0, -1, 0.5 } do
		now += 1
		counts.bytesIn = invalid
		if not status("unavailable") then
			return false, `The reader accepted {invalid} bytes`
		end
	end

	now += 1
	counts = table.clone(GOOD)
	broken = true
	if not status("unavailable") then
		return false, "A failed read looked available"
	end

	now += 1
	broken = false
	if not status("sampling") then
		return false, "An interval spanned a failed read"
	end

	now += 0.5
	counts.packetsIn += 3
	counts.bytesIn += 1000
	counts.packetsOut += 1
	counts.bytesOut += 125

	local rates: any, reason: string? = read()
	if not rates or reason or rates.packetsIn ~= 6 or rates.packetsOut ~= 2 then
		return false, "The first good half second lost its packet rates"
	elseif rates.kilobitsIn ~= 16 or rates.kilobitsOut ~= 2 then
		return false, "The half second's 1,000 and 125 bytes should give 16 and 2 kbit/s"
	end

	return true, nil
end
