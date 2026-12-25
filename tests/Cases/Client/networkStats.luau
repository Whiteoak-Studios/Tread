--[[
    One client's Tread packet rates over Volt's mock, measured against the
    other end of the connection, with two displays opened at different times
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local SLOT: number = 9
local GENERATION: number = 1
local TICK: number = 100
local FRAMES: number = 3 -- Enough for Moves and the View sent with the first one
local START: number = 20
local LATE: number = 0.5 -- Seconds after the first display opens, once the server's handshake has arrived
local WINDOW: number = 2.5 -- Seconds including a delayed refresh
local CLOSE: number = 1e-8

return function (): (boolean, string | nil)
	local now: number = START
	local rig: any = Handle.new({
		clock = function (): number
			return now
		end,
	})

	local totals: any = rig.server.stats(nil)
	local before: any = table.clone(totals)
	local first: any = rig.handle:networkStats()
	local rates: any, reason: string? = first()
	if rates or reason ~= "sampling" then
		return false, "The first display included traffic from before it opened"
	end

	rig.handshake()
	now += LATE
	local second: any = rig.handle:networkStats()
	if second() then
		return false, "The second display reused the first one's reading"
	end

	local late: any = table.clone(totals)
	rig.own(SLOT, GENERATION)
	rig.owner(rig.body(vector.zero, 0, TICK))
	rig.frames(FRAMES)
	rig.step()
	if #rig.moves == 0 or totals.packetsIn <= late.packetsIn or totals.packetsOut <= late.packetsOut then
		return false, "The fixture sent no traffic in one direction"
	end

	now = START + WINDOW
	local function check(read: any, base: any, seconds: number): string?
		local measured: any, problem: string? = read()
		if not measured or problem or measured.seconds ~= seconds then
			return `The display missed its {seconds} second interval, giving {problem}`
		end

		local expected: { [string]: number } = {
			packetsIn = (totals.packetsOut - base.packetsOut) / seconds,
			packetsOut = (totals.packetsIn - base.packetsIn) / seconds,
			kilobitsIn = (totals.bytesOut - base.bytesOut) * 8 / 1000 / seconds,
			kilobitsOut = (totals.bytesIn - base.bytesIn) * 8 / 1000 / seconds,
		}

		for name: string, rate: number in expected do
			if not (math.abs(measured[name] - rate) < CLOSE) then
				return `Over {seconds} seconds {name} read {measured[name]}, expected {rate} from the server`
			end
		end

		return nil
	end

	local failure: string? = check(first, before, WINDOW) or check(second, late, WINDOW - LATE)
	if failure then
		return false, failure
	end

	-- No sends at either end. Polling alone leaves every rate zero
	now += WINDOW
	local idle: any = first()
	if not idle or idle.packetsIn ~= 0 or idle.packetsOut ~= 0 or idle.kilobitsIn ~= 0 or idle.kilobitsOut ~= 0 then
		return false, "The display gave a missing or nonzero rate in an idle interval"
	end

	return true, nil
end
