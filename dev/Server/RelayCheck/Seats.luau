--[[
    A layout's seats and bodies in both copies: each body given one slot in
    both, each viewer seated with its client and tap sinks, the owned bodies
    moved each run, and each client's acknowledgment after it
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Records = require(script.Parent.Records)

local FAR: number = require(ServerScriptService.Server.Config.RelayCheck).far
local OBSERVED: number = require(ServerScriptService.Server.Config.RelayCheck).observed

local WRAP: number = 2 ^ 16 -- The values a block's u16 sequence wraps through
local MASK_BITS: number = 16 -- The sequences before the newest a client's acknowledgment covers
local JUMPS: number = 4 -- The values a state's jump counter wraps through
local WITHHELD: string = "withheld" -- After a viewer's name, its withheld sink's
local UNTURNED: number = 0 -- The facing of a body with no viewer

local Types = require(ServerScriptService.Server.Config.Types.RelayCheck)

type Key = Types.Key
type Seat = Types.Seat
type Body = Types.Body
type Side = Types.Side
type Client = Types.Client
type Check = Types.Check

local Seats = {}

-- The look of a facing, a unit vector on the ground
local function lookOf(facing: number): vector
	return vector.create(-math.sin(facing), 0, -math.cos(facing))
end

-- Each copy's body in a slot, the same in both slot tables
local function spawn(check: Check, kind: string, at: vector, facing: number): number
	local slot: number? = check.serial.copy.Slots.take(kind)
	if slot == nil then
		error(`The copies' slot tables had no slot free for a {kind}`)
	elseif check.workers.copy.Slots.take(kind) ~= slot then
		error("The two copies' slot tables gave a body different slots")
	end

	for _, side: Side in check.sides do
		side.copy.Slots.setEntry(slot, { kind = kind, rig = "A" })
	end

	local state: any = check.serial.copy.State.new()
	state.position = at
	state.facing = facing
	state.mode = "Ground"
	state.grounded = true
	state.groundMaterial = Enum.Material.Grass
	check.states[slot] = state
	check.top = math.max(check.top, slot)

	return slot
end

-- Sinks on both copies for the first viewers' frames, the moderator's, and its target's withheld records
local function observe(check: Check, key: Key, withheld: boolean)
	for _, side: Side in check.sides do
		local name: string = check.names[key]
		if withheld then
			name = `{name} {WITHHELD}`
		end

		local function sink(_: number, data: buffer)
			Records.append(side.record.frames, name, buffer.tostring(data))
			if side == check.serial then
				check.summary.frames += 1
			end
		end

		if withheld then
			side.copy.Taps.observeWithheld(key, sink)
		else
			side.copy.Taps.observe(key, sink)
		end
	end
end

--[[
    Seats every viewer of the plan with its client and a body in both
    copies where it owns one, then the plan's other bodies, a spectate's
    distances, and the tap sinks
--]]

function Seats.seat(check: Check)
	for index: number, seat: Seat in check.plan.seats do
		local key: Key = { Name = seat.name }
		check.names[key] = seat.name
		check.hidden[key] = {}
		check.clients[key] = { newest = 0, received = {} }
		table.insert(check.everyone, key)

		local viewer: any = { key = key, slot = nil, position = seat.at, acknowledged = 0, received = 0, target = nil }
		if seat.owned then
			viewer.slot = spawn(check, "Player", seat.at, seat.facing)
			viewer.look = lookOf(seat.facing)
		end

		check.seated[index] = viewer
		table.insert(check.viewers, viewer)
	end

	for _, body: Body in check.plan.bodies do
		spawn(check, body.kind, body.at, UNTURNED)
	end

	-- A spectate's target's view is made first and the moderator's next, so they sit on different workers
	local moderator: number? = check.plan.moderator
	if moderator then
		for _, side: Side in check.sides do
			side.copy.Relay.setDistance(check.seated[1].key, FAR)
			side.copy.Relay.setDistance(check.seated[moderator].key, FAR)
		end
	end

	for index: number = 1, math.min(OBSERVED, #check.seated) do
		observe(check, check.seated[index].key, false)
	end

	if moderator then
		observe(check, check.seated[moderator].key, false)
		observe(check, check.seated[1].key, true)
	end
end

--[[
    Every owned body moves and turns, now and then jumping, and each owned
    viewer stands where its body does
--]]

function Seats.move(check: Check)
	for _, viewer: any in check.seated do
		local state: any = nil
		if viewer.slot ~= nil then
			state = check.states[viewer.slot]
		end

		if state then
			local step: vector = vector.create((check.random() - 0.5) * 2, 0, (check.random() - 0.5) * 2)
				* check.layout.step
			state.position += step
			state.facing += (check.random() - 0.5) * 2 * check.layout.turn
			if check.random() < check.layout.jump then
				state.jumps = (state.jumps + 1) % JUMPS
			end

			viewer.position = state.position
			viewer.look = lookOf(state.facing)
		end
	end
end

--[[
    Each client's acknowledgment of what it read of the serial copy, which
    both copies take in the next run
--]]

function Seats.acknowledge(check: Check)
	for _, viewer: any in check.viewers do
		local client: Client = check.clients[viewer.key]
		local mask: number = 0
		for back: number = 1, MASK_BITS do
			if client.received[(client.newest - back) % WRAP] then
				mask += 2 ^ (back - 1)
			end
		end

		viewer.acknowledged = client.newest
		viewer.received = mask
	end
end

return Seats
