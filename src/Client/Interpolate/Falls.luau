--[[
    A sleeper's moves as its stretch's records bring them: one lying at a
    new place or yaw starts a fall there from where it lay, or from where an
    earlier fall has it, under the client world's gravity at its tick
--]]

--!strict
--!native
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Sample = require(script.Parent.Sample)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local World = require(script.Parent.Parent.Parent.Step.World)

type Record = Record.Record
type World = State.World

local Places: { [number]: vector } = Store.places
local PlaceYaws: { [number]: number } = Store.placeYaws
local FallTicks: { [number]: number } = Store.fallTicks
local FallFrom: { [number]: vector } = Store.fallFrom
local FallFromYaws: { [number]: number } = Store.fallFromYaws
local FallTo: { [number]: vector } = Store.fallTo
local FallToYaws: { [number]: number } = Store.fallToYaws

-- What a move's record is read into, so a block makes no table
local Moved: Record = Record.new()

local Falls = {}

--[[
    The gravity the client's world gives a relay tick of the render clock.
    The tick is placed by its u16 wrap against the world's clock, the
    server's simulation tick unwrapped, which stays far inside half a wrap
    of every tick a fall is drawn at, then counted in simulation ticks
--]]

local function gravityAt(tick: number): number
	local world: World? = Store.clientWorld
	if not world then
		error("Interpolate drew a fall before Interpolate.start")
	end

	local clock: number = world.clock * Store.rate / Store.simulationRate
	local relay: number = clock + Sequence.difference(tick, clock)

	return World.gravityFor(world, relay * Store.simulationRate / Store.rate)
end

--[[
    Where a moved sleeper's fall puts it at a tick, with its yaw, turned the
    shortest way from where it lay by the share of the fall done, under the
    gravity in force at that tick. Before the move's tick it lies where it
    was, since a move that isn't downward is done at once
--]]

local function falling(slot: number, tick: number): (vector, number)
	local start: number = FallTicks[slot]
	local gravity: number = gravityAt(tick)

	return Sample.fall(FallFrom[slot], FallFromYaws[slot], FallTo[slot], FallToYaws[slot], start, tick, gravity)
end

--[[
    Takes a sleeper's record lying at another place or yaw than its
    stretch's newest as a move, since a reveal repeats on later blocks until
    acknowledged and a repeat must not start the fall again. The fall starts
    at the record's block's tick, from where an earlier fall puts it then,
    or from where it lay
--]]

function Falls.move(slot: number, tick: number, data: buffer, offset: number)
	Record.read(data, offset, Moved, Store.lookLimits)

	local place: vector? = Places[slot]
	local yaw: number = Moved.yaw
	if place == nil then
		Places[slot] = Moved.position
		PlaceYaws[slot] = yaw

		return
	elseif place == Moved.position and PlaceYaws[slot] == yaw then
		return
	end

	local from: vector = place
	local fromYaw: number = PlaceYaws[slot]

	-- Whiteoak TODO: a move during a fall starts from where that fall has it under the gravity heard by the time its
	-- block lands, so a change to its tick or earlier heard after that block leaves the new fall starting where the
	-- old value put it; placing the start again when such a change lands gives the server's
	if FallTicks[slot] ~= nil then
		from, fromYaw = falling(slot, tick)
	end

	FallTicks[slot] = tick
	FallFrom[slot] = from
	FallFromYaws[slot] = fromYaw
	FallTo[slot] = Moved.position
	FallToYaws[slot] = yaw
	Places[slot] = Moved.position
	PlaceYaws[slot] = yaw
end

return Falls
