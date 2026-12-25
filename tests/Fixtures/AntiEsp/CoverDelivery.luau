--[[
    Two stationary enemies and a sliding door. The server edits a fixed wall
    and runs at 20 Hz. Volt.mock's exact launched packets are held or lost
    before its receive callbacks. A synthetic 60 Hz client draws from the
    interpolation ring and tests the visual leaf on the same frame clock.
--]]

--!strict
local roblox: any = require("@lune/roblox")
local Rig = require("../Server/Rig")
local Strict = require("./StrictCover")

local RATE: number = 60
local TICK: number = 3 -- Client frames per relay tick
local OPEN: number = 15 -- Acceptance removes the logical blocker
local CLOSE: number = 51 -- Fully closed and restored
local TRAVEL: number = 12 -- Visual frames each way
local DELAY: number = 12 -- Frames in the delayed stream
local DURATION: number = 180 -- Includes the reference grant's hold and retry
local WIDTH: number = 8

export type Row = {
	tick: number,
	sequence: number,
	queued: number,
	launched: number?,
	received: number?,
	lost: boolean,
	current: number,
	past: number,
	coveredPast: number,
	reveals: number,
	hides: number,
	reason: string,
}

export type Result = {
	profile: string,
	strict: boolean,
	rows: { Row },
	opened: number,
	eligible: number?,
	clear: number?,
	blocked: number?,
	closed: number,
	drawn: number?,
	gone: number?,
	sample: number?,
	ordinary: number?,
	revoked: number?,
}

type Flight = { due: number, packet: any }

local Delivery = {}

-- A leaf one aperture wide slides along Z. A sight line at Z zero touches
-- its trailing edge at half travel, then clears on the following frame.
local function visuallyClear(frame: number): boolean
	local travel: number = math.clamp(math.min(frame - OPEN, CLOSE - frame) / TRAVEL, 0, 1)
	return travel * WIDTH > WIDTH / 2
end

-- Strict draw experiment only. Until the shared render time reaches the
-- first sample, draw that one record at its own tick without changing the
-- clock, fabricating history or extrapolating from an older stretch.
local function firstSample(interpolate: any, ring: any, slot: number, into: any): boolean
	local count: number = buffer.readu8(ring.ringCounts, slot)
	if count == 0 then
		return false
	end

	local base: number = slot * ring.RING
	local first: number = (buffer.readu8(ring.ringHeads, slot) - count + 1) % ring.RING
	local tick: number = buffer.readf64(ring.ringTicks, (base + first) * ring.TICK_BYTES)
	return interpolate.sample(ring.ringTicks, ring.ringRecords, base, first, 1, tick, into)
end
Delivery.firstSample = firstSample

-- Delay the first reveal and hide behind their retries, or lose them.
local function latency(profile: string, first: boolean): number?
	if first and profile == "loss" then
		return nil
	elseif profile == "delay" or (first and profile == "reorder") then
		return DELAY
	end

	return 1
end

function Delivery.run(profile: string, strict: boolean): Result
	local frame: number = 0
	local result: Result = { profile = profile, strict = strict, rows = {}, opened = OPEN, closed = CLOSE }
	local rig: Rig.Rig = Rig.new(function (_: any, server: any)
		server.relay.past = not strict
	end)
	local scope: any = getfenv(rig.Server.start)
	scope.os = {
		clock = function (): number
			return frame / RATE
		end,
	}

	local server: any = rig:start()
	local trial = if strict then Strict.install(rig) else nil
	local tread: any = rig.tread
	local client: any = rig:require(tread.Network.Client)
	local viewer: any = rig.mock.players[1]
	local bot: any = rig.mock:addBot("Across")
	local anti: any = rig:require(tread.Server.AntiEsp)
	local block: any = rig:require(tread.Codec.Block)
	local fields: any = rig:require(tread.Codec.Fields)
	local interpolate: any = rig:require(tread.Client.Interpolate)
	local ring: any = rig:require(tread.Client.Interpolate.Store)
	local state: any = rig:require(tread.Step.State).new()
	local example: any = rig:require(rig.globals.game:GetService("ServerScriptService").Fixtures.Config.Example)
	local limits = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	interpolate.start(example.client().interpolation, rig.shared.rates, limits, fields.compile(rig.shared.fields), {})
	client.Slots.on(interpolate.slots)
	client.flush()
	rig:deliver()

	local center: vector = vector.create(0, rig.floor + 4, 0)
	local size: vector = vector.create(0.5, 10, WIDTH)
	local bounds = {
		cframe = roblox.CFrame.new(center.x, center.y, center.z),
		size = roblox.Vector3.new(size.x, size.y, size.z),
	}
	local remove: () -> () = rig:wall(center, size)
	server:create(viewer, rig:at(-6, 0))
	local target: any = server:create(bot, rig:at(6, 0))
	local slot: number = target._slot
	local sent: { [string]: Row } = {}
	local waiting: { Flight } = {}
	local revealed: boolean = false
	local hidden: boolean = false

	-- Each application block is identified by its full bytes on enqueue,
	-- in the transport packet after launch and in the client's callback.
	local ports: any = rig:require(tread.Server.Relay.Turn.Store).ports
	local send: (keys: { any }, data: buffer) -> () = ports.send
	ports.send = function (keys: { any }, data: buffer)
		send(keys, data)
		if not table.find(keys, viewer) then
			return
		end
		local read: any = block.new()
		block.read(data, read)
		-- Count history taken before acceptance separately from later
		-- open-door history on retries. Only one target is in this scene.
		local covered: number = 0
		local past: number = 0
		if read.revealCount > 0 then
			local reveal: any = read.reveals[1]
			local constants: any = rig:require(tread.Constants)
			past = reveal.pastCount or 0
			for index: number = 1, past do
				local age: number = buffer.readu8(data, reveal.pastAt + (index - 1) * constants.PAST_BYTES)
				if (read.tick - age) * TICK < OPEN then
					covered += 1
				end
			end
		end
		local row: Row = {
			tick = read.tick,
			sequence = read.sequence,
			queued = frame,
			lost = false,
			current = read.recordCount + read.changeCount,
			past = past,
			coveredPast = covered,
			reveals = read.revealCount,
			hides = read.hideCount,
			reason = anti.reason(viewer, slot),
		}
		table.insert(result.rows, row)
		sent[buffer.tostring(data)] = row
	end

	client.Relay.on(function (data: buffer)
		local row: Row = sent[buffer.tostring(data)]
		assert(row and row.launched and not row.received, "Unexpected receipt")
		row.received = frame
		interpolate.receive(data)
		local newest: number, mask: number = interpolate.received()
		client.Move.fire(0, newest, mask, 100, {})
		client.flush()
	end)

	-- Volt.mock has already copied the bytes on launch. Only packets
	-- containing the viewer's exact relay block have an impaired flight.
	local function deliver()
		local queue: { any } = rig.mock._toClient
		for index: number = #queue, 1, -1 do
			local packet: any = queue[index]
			local bytes: string = buffer.tostring(packet.packet)
			for raw: string, row: Row in sent do
				if row.launched == nil and string.find(bytes, raw, 1, true) then
					row.launched = frame
					local first: boolean = (row.reveals > 0 and not revealed) or (row.hides > 0 and not hidden)
					revealed = revealed or row.reveals > 0
					hidden = hidden or row.hides > 0
					local delay: number? = latency(profile, first)
					table.remove(queue, index)
					if delay then
						table.insert(waiting, { due = frame + delay, packet = packet })
					else
						row.lost = true
					end
					break
				end
			end
		end

		while #waiting > 0 do
			local ready: number? = nil
			for index: number, flight: Flight in waiting do
				if flight.due <= frame then
					ready = index
					break
				end
			end
			if not ready then
				break
			end
			table.insert(queue, waiting[ready].packet)
			table.remove(waiting, ready)
		end
		rig.mock:step()
	end

	for index: number = 1, DURATION do
		frame = index
		if frame == OPEN then
			remove()
			server:occlusionChanged(bounds, nil)
		elseif frame == CLOSE then
			rig:wall(center, size)
			server:occlusionChanged(nil, bounds)
		end
		if trial and (frame == OPEN or frame == CLOSE) then
			trial.invalidate()
		end

		if frame % TICK == 0 then
			rig:tick(1)
			local reason: string = anti.reason(viewer, slot)
			if reason == "Clear" then
				result.eligible = result.eligible or frame
			elseif reason == "Hidden" and frame >= CLOSE then
				result.revoked = result.revoked or frame
			end
		end
		deliver()

		if visuallyClear(frame) then
			result.clear = result.clear or frame
		elseif result.clear then
			result.blocked = result.blocked or frame
		end

		interpolate.frame(1 / RATE)
		local drawn: boolean = interpolate.pose(slot, state)
		if drawn then
			result.ordinary = result.ordinary or frame
		elseif strict then
			drawn = firstSample(interpolate, ring, slot, state)
			if drawn then
				result.sample = result.sample or frame
			end
		end
		if drawn then
			assert(state.position.x == 6 and state.position.z == 0, "The client drew a different position")
			assert(not result.gone, "A delayed record reopened the hidden interval")
			result.drawn = result.drawn or frame
		elseif result.drawn then
			result.gone = result.gone or frame
		end
	end

	assert(#waiting == 0, "Packets still in flight")
	return result
end

return Delivery
