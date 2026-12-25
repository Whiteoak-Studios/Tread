--[[
    One display's readings of Tread's client traffic, from the increases in
    Volt's packet and byte counters over the time between two calls
--]]

--!strict
local Math = require(script.Parent.Parent.Step.Math)
local Types = require(script.Parent.Parent.Types)

local KILOBITS_PER_BYTE: number = 8 / 1000 -- Eight bits per byte and a thousand bits per kilobit

type Counters = {
	packetsIn: number,
	packetsOut: number,
	bytesIn: number,
	bytesOut: number,
}

export type Source = (nil) -> Counters?

local Traffic = {}

--[[
    Each reader keeps the values rather than the table Volt updates in
    place. A missed read breaks the interval. The first valid read after
    it, or a read with a lower counter, starts a fresh interval
--]]

function Traffic.reader(source: Source): Types.NetworkReader
	local last: number? = nil
	local packetsIn: number, packetsOut: number = 0, 0
	local bytesIn: number, bytesOut: number = 0, 0

	return function (): (Types.NetworkRates?, ("sampling" | "unavailable")?)
		local ok: boolean, counts: Counters? = pcall(source, nil)
		local now: number = os.clock()
		if
			not ok
			or type(counts) ~= "table"
			or not Math.whole(counts.packetsIn)
			or not Math.whole(counts.packetsOut)
			or not Math.whole(counts.bytesIn)
			or not Math.whole(counts.bytesOut)
			or not Math.finite(now)
		then
			last = nil

			return nil, "unavailable"
		end

		local elapsed: number = last and now - last or 0
		local received: number = counts.packetsIn - packetsIn
		local sent: number = counts.packetsOut - packetsOut
		local incoming: number = counts.bytesIn - bytesIn
		local outgoing: number = counts.bytesOut - bytesOut

		last = now
		packetsIn, packetsOut = counts.packetsIn, counts.packetsOut
		bytesIn, bytesOut = counts.bytesIn, counts.bytesOut

		if not Math.positive(elapsed) or received < 0 or sent < 0 or incoming < 0 or outgoing < 0 then
			return nil, "sampling"
		end

		local rates: Types.NetworkRates = {
			seconds = elapsed,
			packetsIn = received / elapsed,
			packetsOut = sent / elapsed,
			kilobitsIn = incoming * KILOBITS_PER_BYTE / elapsed,
			kilobitsOut = outgoing * KILOBITS_PER_BYTE / elapsed,
		}

		return rates, nil
	end
end

return Traffic
