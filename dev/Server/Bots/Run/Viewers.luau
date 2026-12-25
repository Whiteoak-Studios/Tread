--[[
    Real viewers' packets and bytes launched on Tread's Volt scope over
    each measured interval. Each arrival or counter reset starts a series
--]]

--!strict
type Counters = { read packetsOut: number, read bytesOut: number }
type Last = { bytes: number, packets: number, at: number, series: number }
type Read = { series: number, read: number, seconds: number, bytes: number, packets: number, bytesPerSecond: number }

export type Window = {
	last: { [any]: Last },
	reads: { Read },
	series: number,
	resets: number,
}

local Viewers = {}

function Viewers.new(): Window
	return { last = {}, reads = {}, series = 0, resets = 0 }
end

--[[
    The opening sample is read zero. A new player instance gets a new
    series even if its name is unchanged. Copy counters, since the scope
    may keep the same table between reads
--]]

function Viewers.take(window: Window, key: any, now: number, read: number, stats: Counters)
	local last: Last? = window.last[key]
	local bytes: number, packets: number = stats.bytesOut, stats.packetsOut
	if not last or bytes < last.bytes or packets < last.packets or now < last.at then
		if last then
			window.resets += 1
		end

		window.series += 1
		window.last[key] = { bytes = bytes, packets = packets, at = now, series = window.series }
		return
	end

	local elapsed: number = now - last.at
	if elapsed > 0 then
		table.insert(window.reads, {
			series = last.series,
			read = read,
			seconds = elapsed,
			bytes = bytes - last.bytes,
			packets = packets - last.packets,
			bytesPerSecond = (bytes - last.bytes) / elapsed,
		})

		last.bytes, last.packets, last.at = bytes, packets, now
	end
end

return Viewers
