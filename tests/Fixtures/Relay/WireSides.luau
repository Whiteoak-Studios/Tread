--[[
    The sides the relay's wire cases run on, each a fresh environment's Wire
    by concern beside its Turn and a Turn in a VM of its own, with the byte
    patterns, stand-ins and comparisons the cases write and read with
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local TURN: string = "src/Server/Relay/Turn.luau"

local SLOTS: number = 4096 -- Constants.SLOTS
local RECORD_BYTES: number = 16

-- The Turn module of an environment, its Wire beside it by concern, and a second Turn of a VM of its own
export type Sides = {
	Own: any, -- A worker's own hand-in: its calls and their kinds, and its viewers
	Shared: any, -- The shared hand-in's writer, and the empty bands a reader fills
	SharedRead: any, -- The shared hand-in's readers
	Writer: any, -- A worker's result as the worker writes it
	Reader: any, -- A worker's result as the front reads it
	Copies: any, -- The copy of each view the front and a worker keep level
	Format: any, -- The kinds of a turn's events
	Turn: any,
	Other: any,
}

local WireSides = {}

--[[
    A fresh environment's Turn and its Wire, handed out by concern, beside a
    second Turn loaded in a VM of its own
--]]

function WireSides.sides(): Sides
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Wire: any = globals.require(tread.Server.Relay.Wire)

	return {
		Own = Wire,
		Shared = Wire,
		SharedRead = Wire,
		Writer = Wire,
		Reader = Wire,
		Copies = Wire,
		Format = Wire,
		Turn = globals.require(tread.Server.Relay.Turn),
		Other = Environment.load(TURN),
	}
end

--[[
    Starts a Turn with records as changes, so its world keeps the history a
    reader writes into
--]]

function WireSides.start(turn: any)
	--[[
	    A port that answers nothing
	--]]

	local function none(): any
		return false
	end

	turn.start({
		relayRate = 20,
		enter = 950,
		leave = 1000,
		sleepers = 500,
		npcs = 800,
		weightNear = 1,
		weightFar = 0.5,
		weightShooter = 2,
		weightCone = 1.5,
		shotRate = 10,
		soft = 64000,
		hard = 96000,
		npcNearSquared = 38809,
		npcFarRate = 2,
		earshot = { 1600, 3600, 3600, 3600 },
		outOfView = nil,
		changes = true,
	}, {
		send = none,
		sendWithheld = none,
		heard = none,
		traffic = none,
		isHidden = none,
		valid = none,
		observing = none,
		observes = none,
		relayed = none,
		withheld = none,
	})
end

--[[
    length bytes counting up from seed, so no two fields hold the same
--]]

function WireSides.pattern(length: number, seed: number): buffer
	local data: buffer = buffer.create(length)
	for index: number = 0, length - 1 do
		buffer.writeu8(data, index, (seed + index * 7) % 256)
	end

	return data
end

--[[
    Whether length bytes of a from at match those of b from bAt
--]]

function WireSides.same(a: buffer, at: number, b: buffer, bAt: number, length: number): boolean
	return buffer.readstring(a, at, length) == buffer.readstring(b, bAt, length)
end

--[[
    A Shared for a reader to fill, with the empty bands the shared hand-in
    hands out
--]]

function WireSides.emptyShared(Shared: any): any
	return {
		run = 0,
		tick = 0,
		elapsed = 0,
		wire = 0,
		tune = Shared.tuning(),
		places = 0,
		looks = {},
		lookCount = 0,
		helds = {},
		heldCount = 0,
		observing = false,
		observed = {},
		observedCount = 0,
		kinds = buffer.create(SLOTS),
		teams = buffer.create(SLOTS * 8),
	}
end

--[[
    A stand-in for a view with the fields a view's copy is made from
--]]

function WireSides.view(): any
	return {
		own = nil,
		tracked = {},
		flags = buffer.create(SLOTS * 2),
		generations = buffer.create(SLOTS),
		kinds = buffer.create(SLOTS),
		withheld = nil,
	}
end

--[[
    Why a copy differs from a view in what the front's queries read of it,
    or nil when it doesn't
--]]

function WireSides.differs(s: Sides, copy: any, from: any): string?
	local Turn: any = s.Turn
	if copy.own ~= from.own then
		return `its own came back {copy.own}, not {from.own}`
	elseif (copy.withheld ~= nil) ~= (from.withheld ~= nil) then
		return "its withheld set came back otherwise"
	elseif #copy.tracked ~= #from.tracked then
		return `its tracked list came back {#copy.tracked} long, not {#from.tracked}`
	end

	for index: number, slot: number in from.tracked do
		if copy.tracked[index] ~= slot then
			return `its tracked place {index} came back {copy.tracked[index]}, not {slot}`
		end
	end

	for slot: number = 0, SLOTS - 1 do
		local flags: number = buffer.readu16(from.flags, slot * 2)
		local sent: boolean = bit32.btest(flags, Turn.SENT)
		local owned: boolean = bit32.btest(flags, Turn.OWN)
		local kept: number = buffer.readu16(copy.flags, slot * 2)

		if sent ~= bit32.btest(kept, Turn.SENT) or owned ~= bit32.btest(kept, Turn.OWN) then
			return `slot {slot}'s sent or own mark came back otherwise`
		elseif (sent or owned) and buffer.readu8(copy.generations, slot) ~= buffer.readu8(from.generations, slot) then
			return `slot {slot}'s life came back otherwise`
		elseif sent and buffer.readu8(copy.kinds, slot) ~= buffer.readu8(from.kinds, slot) then
			return `slot {slot}'s kind came back otherwise`
		end

		local withheld: any = from.withheld
		if withheld then
			local marked: boolean = bit32.btest(buffer.readu8(withheld.flags, slot), Turn.WITHHELD)
			if marked ~= bit32.btest(buffer.readu8(copy.withheld.flags, slot), Turn.WITHHELD) then
				return `slot {slot}'s withheld mark came back otherwise`
			elseif marked and buffer.readu8(copy.withheld.lives, slot) ~= buffer.readu8(withheld.lives, slot) then
				return `slot {slot}'s withheld life came back otherwise`
			end
		end
	end

	return nil
end

--[[
    A tap block whose records are those slots' own
--]]

function WireSides.tapOf(slots: { number }): any
	local records: { number } = {}
	for index: number, slot: number in slots do
		records[index] = slot * RECORD_BYTES
	end

	return { recordCount = #slots, records = records }
end

return WireSides
