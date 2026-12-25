--[[
    The relay's seams a handle and a character call between runs: a slot's
    look and Invisible mark, a shot near a viewer, the reveals, a viewer's
    render distance, and a viewer that left
--]]

--!strict
--!native
local Authorization = require(script.Parent.Authorization)
local Calls = require(script.Parent.Calls)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Slots = require(script.Parent.Parent.Slots)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Taps = require(script.Parent.Parent.Taps)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Relay)
local Wire = require(script.Parent.Wire)

local MAX_LOOK: number = Constants.MAX_LOOK
local WRAP: number = Constants.U16_VALUES -- The values a u16 wire number wraps through

type Caps = Types.Caps
type Key = Types.Key
type Values = State.Values
type World = Turn.World

local World: World = Turn.world
local Looks: buffer = World.looks
local LookLengths: buffer = World.lookLengths
local LookVersions: buffer = World.lookVersions
local LookLives: buffer = World.lookLives
local Invisible: buffer = World.invisible
local Header: Wire.Shared = Store.header
local Marked: buffer = Store.marked
local Caps: Caps = Store.caps

local defer: (kind: number, key: Key?, slot: number, value: number) -> () = Calls.defer
local shotNearNow: (key: Key, slot: number, through: number) -> () = Calls.shotNearNow
local revealNow: (slot: number, generation: number) -> () = Calls.revealNow
local revealAllNow: (key: Key, floor: number) -> () = Calls.revealAllNow
local setDistanceNow: (key: Key, distance: number) -> () = Calls.setDistanceNow
local removeNow: (key: Key) -> () = Calls.removeNow

local LookScratch: buffer = buffer.create(MAX_LOOK)

local Seams = {}

-- The refusal of a value that is no slot for the member named, built only then, or nil for a slot. The member
-- raises it at level 2 itself, which names the line that called the member
local function checkSlot(slot: number, member: string): string?
	if Slots.valid(slot) then
		return nil
	end

	return `Relay.{member} takes one of the slot table's slots, not {slot}`
end

-- A copy of length bytes of source from at, in a buffer of its own
local function slice(source: buffer, at: number, length: number): buffer
	local part: buffer = buffer.create(length)
	buffer.copy(part, 0, source, at, length)

	return part
end

-- Marks a slot whose look or Invisible mark changed for the workers' next hand-in
local function mark(slot: number)
	if Store.workers and buffer.readu8(Marked, slot) == 0 then
		buffer.writeu8(Marked, slot, 1)
		Header.lookCount += 1
		Header.looks[Header.lookCount] = slot
	end
end

--[[
    Sets a slot's look, the game's slot-table fields, for its current
    life. Each viewer currently sent it gets the change on its next flush,
    and one not sent it gets it with its next reveal
--]]

function Seams.setLook(slot: number, look: Values)
	if not Store.started then
		error("Relay.setLook ran before Relay.start", 2)
	end

	local refusal: string? = checkSlot(slot, "setLook")
	if refusal then
		error(refusal, 2)
	elseif type(look) ~= "table" then
		error(`Relay.setLook takes the look's fields in a table, not a {typeof(look)}`, 2)
	end

	local length: number = Fields.write(Store.layout.slot, look, LookScratch, 0)
	local generation: number = Slots.get(slot)

	-- The change is handed to the taps while the life's look before it is still there, empty for none
	if Taps.reliable then
		local previous: number = 0
		if buffer.readu8(LookLives, slot) == generation + 1 then
			previous = buffer.readu8(LookLengths, slot)
		end

		Taps.look(slot, slice(Looks, slot * MAX_LOOK, previous), slice(LookScratch, 0, length))
	end

	buffer.copy(Looks, slot * MAX_LOOK, LookScratch, 0, length)
	buffer.writeu8(LookLengths, slot, length)
	buffer.writeu8(LookLives, slot, generation + 1)
	buffer.writeu16(LookVersions, slot * 2, (buffer.readu16(LookVersions, slot * 2) + 1) % WRAP)
	mark(slot)
end

--[[
    Puts a slot's current life in Invisible mode or takes it out: while on,
    no other viewer is sent it, teammates included, so each one sent it gets
    a hide on its next run and nothing hears its steps
--]]

function Seams.setInvisible(slot: number, on: boolean)
	local refusal: string? = checkSlot(slot, "setInvisible")
	if refusal then
		error(refusal, 2)
	elseif type(on) ~= "boolean" then
		error(`Relay.setInvisible takes true or false, not {on}`, 2)
	end

	-- A run that left a viewer has its footsteps carried by the next, which judges them by that run's own marks
	if Caps.left > 0 then
		Turn.hush()
	end

	local previous: number = buffer.readu8(Invisible, slot)
	if on then
		local generation: number = Slots.get(slot)
		buffer.writeu8(Invisible, slot, generation + 1)
	else
		buffer.writeu8(Invisible, slot, 0)
	end

	buffer.writeu8(Store.invisibleTouched, slot, 1)
	if previous ~= buffer.readu8(Invisible, slot) then
		Authorization.invalidate()
	end
	mark(slot)
end

--[[
    A shooter's bullet passed near a viewer, so the shooter's record goes
    to it at no less than shotNear.rate for shotNear.seconds and weighs
    twice in its queue, while the viewer is sent the shooter
--]]

function Seams.shotNear(key: Key, slot: number)
	local refusal: string? = checkSlot(slot, "shotNear")
	if refusal then
		error(refusal, 2)
	end

	local through: number = Store.runTick + Store.shotTicks
	if Store.out then
		defer(Wire.SHOT_NEAR, key, slot, through)
	else
		shotNearNow(key, slot, through)
	end
end

--[[
    Gives every viewer currently sent a slot a fresh pending reveal of it,
    with its record and its look in the same block, and no other viewer
    anything, as a sleeper's move needs
--]]

function Seams.reveal(slot: number)
	local refusal: string? = checkSlot(slot, "reveal")
	if refusal then
		error(refusal, 2)
	end

	local generation: number = Slots.get(slot)
	if Store.out then
		defer(Wire.REVEAL, nil, slot, generation)
	else
		revealNow(slot, generation)
	end
end

--[[
    Makes every character a viewer is currently sent a pending reveal again,
    with its look and held item in the same block, and its own character's
    look entry too, as a spectate's start and switch need of the target's
    view and its end of the moderator's own. Its records go whole until a
    block from the next run on is acknowledged
--]]

function Seams.revealAll(key: Key)
	local floor: number = Store.run + 1
	if Store.out then
		Authorization.invalidate()
		defer(Wire.REVEAL_ALL, key, 0, floor)
	else
		revealAllNow(key, floor)
	end
end

--[[
    Keeps the render distance a viewer's client sent, in studs, held to
    relevancy.leave, which its relevancy reaches from its next turn until
    it sends another or leaves
--]]

function Seams.setDistance(key: Key, distance: number)
	if not Store.started then
		error("Relay.setDistance ran before Relay.start", 2)
	elseif type(distance) ~= "number" or not (distance > 0) then
		error(`Relay.setDistance takes a render distance in studs above 0, not {distance}`, 2)
	end

	if Store.out then
		defer(Wire.SET_DISTANCE, key, 0, distance)
	else
		setDistanceNow(key, distance)
	end
end

--[[
    Forgets a viewer that left, with everything pending for it
--]]

function Seams.remove(key: Key)
	if Store.out then
		Authorization.invalidate()
		defer(Wire.REMOVE, key, 0, 0)
	else
		removeNow(key)
	end
end

return Seams
