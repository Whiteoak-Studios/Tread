--[[
    Both copies of the relay as the check runs them: each started on ports
    that write to its record, run on empty lists until copy B's workers are
    ready, and copy B's round brought in after each run
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Records = require(script.Parent.Records)

local READY: number = require(ServerScriptService.Server.Config.RelayCheck).ready

local BITS: number = 8 -- A byte's, each one slot's answer in a viewer's row of anti-ESP's answers
local ALL_SHOWN: number = 255 -- A row's byte with every slot's bit set
local LYING: number = 2 -- Anti-ESP's kind for a sleeper or body, whose answer a worker reads from its bit alone
local NO_TEAM: number = 0 / 0 -- An answered team for none, which equals no team, itself included

local Types = require(ServerScriptService.Server.Config.Types.RelayCheck)

type Key = Types.Key
type Copy = Types.Copy
type Side = Types.Side
type Client = Types.Client
type Check = Types.Check

local Copies = {}

-- Every port of one copy, each writing to the copy's record of the run, the serial copy's feeding the clients
local function start(check: Check, side: Side, server: { [string]: any })
	local copy: Copy = side.copy
	local slots: number = copy.Constants.SLOTS
	local row: number = slots // BITS
	local kinds: buffer = buffer.create(slots)
	local teams: buffer = buffer.create(slots * 8)
	buffer.fill(kinds, 0, LYING)
	for slot: number = 0, slots - 1 do
		buffer.writef64(teams, slot * 8, NO_TEAM)
	end

	local function send(keys: { Key }, data: buffer)
		local bytes: string = buffer.tostring(data)
		for _, key: Key in keys do
			Records.append(side.record.blocks, check.names[key], bytes)
		end

		if side ~= check.serial then
			return
		end

		check.summary.blocks += 1
		copy.Block.read(data, check.scratch)
		check.summary.reveals += check.scratch.revealCount
		check.summary.hides += check.scratch.hideCount

		local sequence: number = buffer.readu16(data, 0)
		for _, key: Key in keys do
			local client: Client = check.clients[key]
			client.received[sequence] = true
			if client.newest == 0 or copy.Sequence.difference(sequence, client.newest) > 0 then
				client.newest = sequence
			end
		end
	end

	local function sendWithheld(keys: { Key }, data: buffer)
		local bytes: string = buffer.tostring(data)
		for _, key: Key in keys do
			Records.append(side.record.withheld, check.names[key], bytes)
		end

		if side == check.serial then
			check.summary.withheld += 1
		end
	end

	local function isHidden(viewer: any, slot: number): boolean
		Records.append(side.record.asks, check.names[viewer.key], `{slot}`)
		if side == check.serial then
			check.summary.asks += 1
		end

		local own: { [number]: boolean }? = check.hidden[viewer.key]

		return own ~= nil and own[slot] == true
	end

	-- Each mark the workers' stand-in sent in an ask's place, kept with the asks, which the comparison reads as a set
	local function asked(viewer: any, marked: { number }, count: number)
		for index: number = 1, count do
			Records.append(side.record.asks, check.names[viewer.key], `{marked[index]}`)
		end
	end

	-- As the serial copy's isHidden answers: every slot read from its bit, set unless hidden from the viewer, and
	-- every quiet bit set, since a sleeper's or body's kind lets every ask go back as a mark
	local function answers(list: { any }): { kinds: buffer, teams: buffer, visible: buffer, quiet: buffer }
		local visible: buffer = buffer.create(#list * row)
		local quiet: buffer = buffer.create(#list * row)
		buffer.fill(visible, 0, ALL_SHOWN)
		buffer.fill(quiet, 0, ALL_SHOWN)

		for index: number, viewer: any in list do
			for slot: number, off: boolean in check.hidden[viewer.key] or {} do
				if off then
					local at: number = (index - 1) * row + slot // BITS
					local cleared: number =
						bit32.band(buffer.readu8(visible, at), bit32.bnot(bit32.lshift(1, slot % BITS)))
					buffer.writeu8(visible, at, cleared)
				end
			end
		end

		return { kinds = kinds, teams = teams, visible = visible, quiet = quiet }
	end

	local layoutOf: any = copy.Fields.compile(check.settings.shared.fields)
	copy.Slots.start(check.settings.server.slots.reserve)
	local function trafficOf(key: Key): number
		return check.traffic[key] or 0
	end

	copy.Relay.start(
		{ shared = check.settings.shared, server = server, layout = layoutOf },
		send,
		sendWithheld,
		trafficOf,
		isHidden,
		answers,
		asked
	)

	copy.Taps.start({
		layout = layoutOf,
		wearing = copy.Relay.wearing,
		reason = function (key: Key, slot: number): string
			local own: { [number]: boolean }? = check.hidden[key]
			if own and own[slot] then
				return "Hidden"
			end

			return "Clear"
		end,
	})
end

--[[
    Starts both copies on the same server settings, copy A's relay with no
    workers and copy B's with them, then makes the settings' call
--]]

function Copies.start(check: Check)
	local relaySettings: { [string]: any } = check.settings.server.relay or {}
	local serialServer: { [string]: any } = table.clone(check.settings.server)
	serialServer.relay = { changes = relaySettings.changes }
	local workersServer: { [string]: any } = table.clone(check.settings.server)
	workersServer.relay =
		{ changes = relaySettings.changes, workers = check.settings.workers, timeout = check.settings.timeout }

	start(check, check.serial, serialServer)
	start(check, check.workers, workersServer)
	check.settings.started()
end

--[[
    Runs both copies with the same empty lists until every one of copy B's
    workers is ready, so no view is made in process, and false with the
    mismatch kept when they aren't ready in time
--]]

function Copies.ready(check: Check): boolean
	local ready: number = 0
	local readyBy: number = os.clock() + READY
	repeat
		check.tick += 1
		for _, side: Side in check.sides do
			side.copy.Relay.run(check.tick, {}, {}, {})
		end

		local _, _, count: number = check.workers.copy.Relay.homes()
		ready = count
		local waiting: boolean = ready < check.settings.workers
		if waiting and os.clock() >= readyBy then
			local missing: string = `{ready} of copy B's {check.settings.workers} workers were ready after {READY} s`
			Records.keep(check.summary, `{check.plan.name}: {missing}`)
			return false
		elseif waiting then
			check.wait()
		end
	until not waiting

	return true
end

-- Copy B's round, brought in at a later Heartbeat once its finish answers true, or why not
function Copies.land(check: Check): string?
	local ends: number = os.clock() + check.settings.timeout
	repeat
		check.wait()

		local ran: boolean, finished: any = pcall(check.workers.copy.Relay.finish)
		if not ran then
			return `copy B's finish threw: {finished}`
		elseif finished then
			return nil
		end
	until os.clock() >= ends

	return `copy B's round was not in {check.settings.timeout} s after its run`
end

return Copies
