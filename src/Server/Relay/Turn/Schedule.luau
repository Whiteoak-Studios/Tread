--[[
    What a viewer's turn lists for each slot it holds anything for: its hide,
    reveal and look entries, and each record its band's tick owes or queues,
    with the queue's order placeRecords sorts by
--]]

--!strict
--!native
local Crowd = require(script.Parent.Crowd)
local Pending = require(script.Parent.Pending)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

-- The most band ticks a pair's credit holds once a turn that follows a missed one adds every relay tick since: one
-- owed, as a record cut keeps, and this run's, the most any other turn leaves it with
local MOST_CREDIT: number = 2

-- What a viewer holds for a slot, a bit each but the last three, which count the band edges the slot is inside, from
-- the outermost in, so 0 is the farthest band
local RELEVANT: number = 2 ^ 0 -- Inside its relevancy for the slot's kind
local CULLED: number = 2 ^ 2 -- Relevant and hidden by anti-ESP this run, so its steps may be heard
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local REVEAL: number = 2 ^ 4 -- A reveal pending
local HIDE: number = 2 ^ 5 -- A hide pending
local LOOK: number = 2 ^ 7 -- The look pending
local HELD: number = 2 ^ 9 -- The held item pending
local OWN: number = 2 ^ 11 -- The viewer's own character, whose looks it is given and which it is never sent
local OUTSIDE: number = 2 ^ 12 -- Held to the out-of-view rate on its last run, so it is owed a record once it isn't
local EDGES_AT: number = 13 -- The first of the edge count's bits
local EDGES_WIDTH: number = 3 -- Its bits, which count up to Constants.MAX_BANDS less 1 edges
local EDGES: number = (2 ^ EDGES_WIDTH - 1) * 2 ^ EDGES_AT -- All of them, cleared whenever relevancy is
local KEEP: number = RELEVANT + SENT + REVEAL + HIDE + LOOK + HELD + OWN -- Any of these keeps a slot tracked

type Lists = Types.Lists
type OutOfView = Types.OutOfView
type View = Types.View
type World = Types.World

local KIND_CODES: { [string]: number } = Store.KIND_CODES
local PLAYER: number = KIND_CODES.Player
local NPC: number = KIND_CODES.Npc

local World: World = Store.world
local Present: buffer = World.present
local Kinds: buffer = World.kinds
local Changed: buffer = World.changed
local Lists: Lists = Store.lists

local cap: (view: View, origin: vector) -> boolean = Crowd.cap
local settle: (view: View, slot: number, flags: number, wanted: boolean, generation: number) -> number = Pending.settle
local untrack: (view: View, slot: number) -> () = Pending.untrack

local Schedule = {}

-- The higher of two listed records' places in the queue
function Schedule.ahead(a: number, b: number): boolean
	local priorities: buffer = Lists.priorities

	return buffer.readf64(priorities, a * 8) > buffer.readf64(priorities, b * 8)
end

--[[
    Lists what each slot the viewer holds anything for has pending, last
    tracked first: one no longer handed in ends, one holding nothing is let go,
    the rest list a hide, reveal or look entry, and a sent player's or NPC's
    record comes on its band's tick with a change or a repeat to send: owed
    once its floor is due, else queued by its weight times the relay ticks
    since its last, a player outside the crowd cap at the cap's rates and in
    a queue placed last. A player out of the cone past the out-of-view radius,
    no recent shooter, is held to that rate. Gives each list's count in order

    @ looking | the viewer's look, or with no out-of-view rate its body's
    facing, nil for a viewer with no body
    @ zoomed | whether its players go at the nearest band's aim and floor
    wherever they stand, their weights still their own band's

    @ missed | the relay ticks since the view's last turn when this turn
    follows a run it was left, whose credit each pair takes in full, held to
    MOST_CREDIT; 0 for any other turn, whose credit is one run's
--]]

function Schedule.schedule(
	view: View,
	own: number?,
	origin: vector,
	looking: vector?,
	zoomed: boolean,
	missed: number
): (number, number, number, number, number, number)
	local hides: number, reveals: number, restyles: number, floors: number, fills: number = 0, 0, 0, 0, 0
	local hideList: { number } = Lists.hides
	local revealList: { number } = Lists.reveals
	local restyleList: { number } = Lists.restyles
	local floorList: { number } = Lists.floors
	local fillList: { number } = Lists.fills
	local priorities: buffer = Lists.priorities
	local bands: number = Store.tune.bands
	local aims: { number } = Store.tune.aims
	local floorRates: { number } = Store.tune.floors
	local positions: { vector } = Store.radii.grid.positions
	local tracked: { number } = view.tracked
	local viewFlags: buffer = view.flags
	local shotUntil: buffer = view.shotUntil
	local aimCredits: buffer = view.aim
	local floorCredits: buffer = view.floor
	local lastRecord: buffer = view.lastRecord
	local repeats: buffer = view.repeats
	local run: number = Store.run
	local runTick: number = Store.runTick
	local elapsed: number = Store.elapsed
	local relayRate: number = Store.relayRate
	local stillTicks: number = Store.stillTicks
	local weightNear: number = Store.weightNear
	local weightFar: number = Store.weightFar
	local weightShooter: number = Store.weightShooter
	local weightCone: number = Store.weightCone
	local shotRate: number = Store.shotRate
	local npcFarRate: number = Store.npcFarRate

	local cone: OutOfView? = Store.outOfViewRate
	local cosineSquared: number, radiusSquared: number, coneRate: number = 0, 0, 0
	local wide: boolean = false
	if cone then
		cosineSquared = cone.cosineSquared
		radiusSquared = cone.radiusSquared
		coneRate = cone.rate
		wide = cone.wide
	end

	-- Past the crowd cap's members, each player is held to the cap's rates and its fill queued after every other
	local capping: boolean = Store.tune.crowdSize > 0 and cap(view, origin)
	local members: buffer = Crowd.members
	local turn: number = Crowd.turns
	local crowdRate: number = Store.tune.crowdRate
	local crowdFloor: number = Store.tune.crowdFloor
	local restList: { number } = Lists.rest
	local rested: number = 0

	for index: number = #tracked, 1, -1 do
		local slot: number = tracked[index]
		local flags: number = buffer.readu16(viewFlags, slot * 2)
		local present: boolean = buffer.readu32(Present, slot * 4) == run

		if not present and slot ~= own then
			-- A body no longer handed in is relevant to no one, and whatever the viewer was sent of it ends
			flags = bit32.band(flags, bit32.bnot(RELEVANT + EDGES + CULLED))
			flags = settle(view, slot, flags, false, buffer.readu8(view.generations, slot))
			buffer.writeu16(viewFlags, slot * 2, flags)
		end

		if not bit32.btest(flags, KEEP) then
			untrack(view, slot)
			continue
		end

		if bit32.btest(flags, HIDE) then
			hides += 1
			hideList[hides] = slot
		elseif not present then
			continue
		elseif bit32.btest(flags, REVEAL) then
			reveals += 1
			revealList[reveals] = slot
		elseif bit32.btest(flags, LOOK + HELD) and bit32.btest(flags, SENT + OWN) then
			restyles += 1
			restyleList[restyles] = slot
		end

		if not present or not bit32.btest(flags, SENT) or bit32.btest(flags, REVEAL + HIDE) then
			continue
		end

		local kind: number = buffer.readu8(Kinds, slot)
		if kind ~= PLAYER and kind ~= NPC then
			continue
		end

		local offset: vector = positions[slot + 1] - origin
		local within: number = bit32.extract(flags, EDGES_AT, EDGES_WIDTH)
		local aimRate: number
		local floorRate: number
		local weight: number = weightFar
		local rest: boolean = false

		if kind == NPC then
			aimRate = npcFarRate
			if within ~= 0 then
				aimRate = relayRate
				weight = weightNear
			end

			floorRate = aimRate
		else
			-- Its band's place from 1, the nearest inside every edge, whose rates a zoomed viewer is sent it at
			local band: number = bands - within
			if band == 1 then
				weight = weightNear
			end

			if zoomed then
				band = 1
			end

			aimRate = aims[band]
			floorRate = floorRates[band]

			-- The cap's rates never raise a player's own
			if capping and buffer.readf64(members, slot * 8) ~= turn then
				rest = true
				aimRate = math.min(aimRate, crowdRate)
				floorRate = math.min(floorRate, crowdFloor)
			end
		end

		local shooter: boolean = buffer.readu32(shotUntil, slot * 4) >= runTick
		if shooter then
			aimRate = math.max(aimRate, shotRate)
			floorRate = math.max(floorRate, shotRate)
			weight *= weightShooter
		end

		-- The cone weighs where the out-of-view rate looks, and without one, the half space ahead of the body. The
		-- out-of-view cone around the look, a unit vector, is measured on the ground alone with no square root, so
		-- one straight above or below is inside
		local inside: boolean = false
		if looking then
			if cone then
				local along: number = offset.x * looking.x + offset.z * looking.z
				local reach: number = (offset.x * offset.x + offset.z * offset.z) * cosineSquared

				if wide then
					inside = along >= 0 or along * along <= reach
				else
					inside = along >= 0 and along * along >= reach
				end
			else
				inside = vector.dot(offset, looking) > 0
			end
		end

		if inside then
			weight *= weightCone
		end

		local outside: boolean = false
		if cone and looking and not inside and kind == PLAYER and not shooter then
			outside = vector.dot(offset, offset) > radiusSquared
			if outside then
				aimRate = math.min(aimRate, coneRate)
				floorRate = math.min(floorRate, coneRate)
			end
		end

		-- Each band tick's credit for every relay tick since the last run, so its rate keeps its seconds, and after a
		-- run the viewer was left, for every relay tick since its last turn
		local aim: number
		local floor: number
		if missed > 0 then
			aim = math.min(buffer.readf32(aimCredits, slot * 4) + aimRate * missed / relayRate, MOST_CREDIT)
			floor = math.min(buffer.readf32(floorCredits, slot * 4) + floorRate * missed / relayRate, MOST_CREDIT)
		else
			aim = buffer.readf32(aimCredits, slot * 4) + math.min(aimRate * elapsed / relayRate, 1)
			floor = buffer.readf32(floorCredits, slot * 4) + math.min(floorRate * elapsed / relayRate, 1)
		end

		if outside then
			buffer.writeu16(viewFlags, slot * 2, bit32.bor(flags, OUTSIDE))
		elseif bit32.btest(flags, OUTSIDE) then
			-- Back from the out-of-view rate, so it is owed a record this run, in the hard room
			buffer.writeu16(viewFlags, slot * 2, bit32.band(flags, bit32.bnot(OUTSIDE)))
			aim = math.max(aim, 1)
			floor = math.max(floor, 1)
		end

		if aim < 1 then
			buffer.writef32(aimCredits, slot * 4, aim)
			buffer.writef32(floorCredits, slot * 4, floor)

			continue
		end

		local last: number = buffer.readu32(lastRecord, slot * 4)
		local still: boolean = buffer.readu32(Changed, slot * 4) <= last and buffer.readu8(repeats, slot) == 0

		-- Its band tick passes with nothing to send while it stays still
		if still and runTick - last < stillTicks then
			buffer.writef32(aimCredits, slot * 4, aim - 1)
			buffer.writef32(floorCredits, slot * 4, math.max(floor - 1, 0))

			continue
		end

		buffer.writef32(aimCredits, slot * 4, aim)
		buffer.writef32(floorCredits, slot * 4, floor)
		buffer.writef64(priorities, slot * 8, weight * (runTick - last))

		if floor >= 1 then
			floors += 1
			floorList[floors] = slot
		elseif rest then
			rested += 1
			restList[rested] = slot
		else
			fills += 1
			fillList[fills] = slot
		end
	end

	return hides, reveals, restyles, floors, fills, rested
end

return Schedule
