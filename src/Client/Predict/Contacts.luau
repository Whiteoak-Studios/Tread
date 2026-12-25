--[[
    The live hulls an owner's command meets. A nearby runner starts from
    its newest visible record and closes the gap up to the owner's tick,
    stopping at the owner's face
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Interpolate = require(script.Parent.Parent.Interpolate)
local Prediction = require(script.Parent.Store)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Parent.Interpolate.Store)

local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local SKIN: number = Constants.SKIN
local ROUNDING: number = (Constants.RECORD_QUANTUM + Constants.POSITION_QUANTUM) / 2 -- Both centers' rounding

type State = State.State
type World = State.World

type Contact = {
	slot: number,
	body: State, -- The newest sample, with its position advanced only in the step's copy
	tick: number?,
	position: vector, -- The sample's place before advancing it
}

local Visible: { [State]: Contact } = {} -- Drawn state to its slot, from checkout to release
local Bodies: { State } = {} -- Each command's list in the frame's order

local Pending: { [State]: number } = {} -- Revealed but still waiting for a first pose

local Picture: State = State.new() -- One nearby rig at this frame's render time

-- The owner may be drawn more than once for the body, eye and game reads. Each starts at the same place.
local Previous: vector? = nil
local Epoch: number = 0
local Blocked: Contact? = nil
local Catching: Contact? = nil
local Delta: number = 0

local Contacts = {}

-- Links a drawn body to the samples of its slot for as long as it stays in view
function Contacts.show(slot: number, drawn: State)
	Pending[drawn] = slot
	Visible[drawn] = { slot = slot, body = State.new(), tick = nil, position = vector.zero }
end

--[[
    Drops a slot's last sample and the hull the previous frame left for
    prediction. Its rig can stay frozen while the slot is out of view
--]]

function Contacts.hide(drawn: State?, bodies: { State })
	if drawn then
		Pending[drawn] = nil
		if Blocked == Visible[drawn] then
			Blocked = nil
		end
		if Catching == Visible[drawn] then
			Catching = nil
		end
		Visible[drawn] = nil
		local place: number? = table.find(bodies, drawn)
		if place then
			table.remove(bodies, place)
		end
	end
end

-- A new runner starts blocking on the first frame its delayed pose exists, before the owner steps or draws.
function Contacts.prepare(bodies: { State }, dt: number)
	Delta = dt
	Catching = Blocked
	Blocked = nil
	Previous = if Prediction.body and Prediction.drawn.grounded then Prediction.drawn.position else nil
	Epoch = Prediction.drawn.epoch
	for drawn, slot in Pending do
		local kind: string? = Store.kinds[slot]
		if kind ~= "Player" and kind ~= "Npc" then
			Pending[drawn] = nil
			continue
		end
		if Store.hides[slot] or Store.withheld[slot] then
			Pending[drawn] = nil
			continue
		end
		if not Interpolate.pose(slot, drawn) then
			continue
		end
		Pending[drawn] = nil
		if drawn.platform == 0 and drawn.grounded and not table.find(bodies, drawn) then
			table.insert(bodies, drawn)
		end
	end
end

--[[
    Sweep the horizontal move against a stationary hull. During prediction
    this is the runner moving from its newest record to the owner's tick.
    During drawing it is the owner moving against the rig on screen.
--]]

local function approach(owner: vector, from: vector, to: vector, gap: number): vector
	local dx: number, dz: number = to.x - from.x, to.z - from.z
	local enterX: number, exitX: number = Hulls.slab(owner.x - from.x, gap, dx)
	local enterZ: number, exitZ: number = Hulls.slab(owner.z - from.z, gap, dz)
	local enter: number = math.max(enterX, enterZ)

	if enter >= 0 and enter < math.min(exitX, exitZ) and enter <= 1 then
		return vector.create(from.x + dx * enter, to.y, from.z + dz * enter)
	end

	-- A first reveal or a gap in the records can start the move inside a hull.
	-- Keep the near face on an inward move and let a separating move leave it.
	local sx: number, sz: number = from.x - owner.x, from.z - owner.z
	if math.abs(sx) < gap and math.abs(sz) < gap and sx * dx + sz * dz < 0 then
		to = vector.create(from.x, to.y, from.z)
	end
	local x: number, z: number = to.x - owner.x, to.z - owner.z
	if math.abs(x) < gap and math.abs(z) < gap then
		if math.abs(x) > math.abs(z) then
			return vector.create(owner.x + math.sign(x) * gap, to.y, to.z)
		else
			return vector.create(to.x, to.y, owner.z + (if z < 0 then -gap else gap))
		end
	end
	return to
end

-- The relay rounds more coarsely than the owner. A contact at rest can read a fraction of a record too far
local function settle(owner: vector, to: vector, gap: number): vector
	local x: number, z: number = to.x - owner.x, to.z - owner.z
	if math.abs(z) < gap and math.abs(math.abs(x) - gap) <= ROUNDING then
		return vector.create(owner.x + math.sign(x) * gap, to.y, to.z)
	elseif math.abs(x) < gap and math.abs(math.abs(z) - gap) <= ROUNDING then
		return vector.create(to.x, to.y, owner.z + math.sign(z) * gap)
	end

	return to
end

--[[
    A nearby grounded runner's hull from its slot's last two records. Its
    travel stops at the interpolation limit, and an old sample, a rider or
    a body off the ground keeps the ordinary drawn hull
--]]

local function runner(drawn: State, owner: State, world: World, gap: number, reach: number): State?
	local contact: Contact? = Visible[drawn]
	if not contact then
		return drawn
	end

	local slot: number = contact.slot
	local kind: string? = Store.kinds[slot]
	if (kind ~= "Player" and kind ~= "Npc") or Store.hides[slot] or Store.withheld[slot] then
		return nil
	end

	local offset: vector = owner.position - drawn.position
	if
		not owner.grounded
		or owner.platform ~= 0
		or owner.moveMode ~= "Walk"
		or not drawn.grounded
		or drawn.platform ~= 0
		or drawn.posture == "Downed"
		or drawn.moveMode ~= "Walk"
		or math.abs(offset.x) > reach
		or math.abs(offset.z) > reach
	then
		return drawn
	end

	local count: number = buffer.readu8(Store.ringCounts, slot)
	if count == 0 then
		return nil
	end

	local base: number = slot * RING
	local head: number = buffer.readu8(Store.ringHeads, slot)
	local tick: number = buffer.readf64(Store.ringTicks, (base + head) * TICK_BYTES)

	local sample: State = contact.body
	-- At a low relay rate a fractional render tick can still belong to the newest record.
	local stale: boolean = tick < math.floor(Store.renderTime)
	if stale then
		contact.tick = nil
		if not Interpolate.pose(slot, sample) then
			return nil
		end
	elseif tick ~= contact.tick then
		Interpolate.sample(Store.ringTicks, Store.ringRecords, base, head, count, tick, sample)
		contact.tick = tick
		contact.position = sample.position
	end

	if sample.epoch ~= drawn.epoch or sample.posture == "Downed" then
		return nil
	elseif
		not sample.grounded
		or sample.platform ~= 0
		or math.abs(sample.position.y - owner.position.y) > world.settings.stepHeight
	then
		return drawn
	elseif stale then
		return sample
	end

	-- A relay tick wraps on its own clock. Place it beside the simulation tick before counting the lead
	local rate: number = Store.rate
	local clock: number = world.clock * rate / Store.simulationRate
	local relay: number = clock + Sequence.difference(tick, clock)
	local at: number = world.clock + Sequence.difference(world.tick, world.clock)
	local elapsed: number = math.clamp(at * world.delta - relay / rate, 0, Store.delayMax)

	local velocity: vector = sample.velocity
	local target: vector = contact.position + vector.create(velocity.x * elapsed, 0, velocity.z * elapsed)
	local place: vector = approach(owner.position, contact.position, target, gap - ROUNDING)
	sample.position = settle(owner.position, place, gap)

	return sample
end

-- A runner can cover the render delay, one prediction horizon and this step before meeting the owner
local function bounds(settings: State.Settings, delta: number): (number, number)
	local gap: number = settings.radius + settings.radius + SKIN
	local reach: number = gap + math.max(settings.walk, settings.sprint) * (2 * Store.delayMax + delta)

	return gap, reach
end

--[[
    The live hulls for a single prediction or replay step. Hiding, changing
    kind or losing a slot can happen between frames, before the next draw
    rebuilds the list
--]]

function Contacts.bodies(world: World, owner: State): { State }
	local gap: number, reach: number = bounds(world.settings, world.delta)

	table.clear(Bodies)
	for _, drawn: State in world.bodies do
		local body: State? = runner(drawn, owner, world, gap, reach)
		if body then
			table.insert(Bodies, body)
		end
	end

	return Bodies
end

-- The prior frame may have stopped on a runner which has now cleared the path. Close that visual
-- distance at up to twice the faster stride while the same runner is still nearby.
local function catchUp(from: vector, to: vector, settings: State.Settings, reach: number): vector
	local delta: vector = vector.create(to.x - from.x, 0, to.z - from.z)
	local length: number = vector.magnitude(delta)
	local limit: number = 2 * math.max(settings.sprint, settings.walk) * Delta
	if length > limit and length <= reach then
		return vector.create(from.x, to.y, from.z) + delta * (limit / length)
	end

	return to
end

-- Render poses the remote rigs after this draw. Test against the frame they will show now,
-- following the owner's actual path so a crossing runner cannot carry the view sideways.
function Contacts.draw(world: World, owner: State, place: vector): vector
	if not owner.grounded or owner.platform ~= 0 or owner.moveMode ~= "Walk" then
		return place
	end

	local gap: number, reach: number = bounds(world.settings, world.delta)
	local previous: vector? = if Epoch == owner.epoch then Previous else nil
	if previous and vector.magnitude(previous - place) > reach then
		previous = nil
	end

	for _, drawn: State in world.bodies do
		local sample: State? = runner(drawn, owner, world, gap, reach)
		if not sample or sample == drawn then
			continue
		end

		local contact: Contact = Visible[drawn]
		-- A stale sample already uses this frame's pose.
		local shown: State = sample
		if contact.tick then
			if not Interpolate.pose(contact.slot, Picture) then
				continue
			end
			shown = Picture
		end
		if shown.epoch ~= drawn.epoch or shown.platform ~= 0 or not shown.grounded or shown.posture == "Downed" then
			continue
		end

		local before: vector = place
		if contact == Catching and previous then
			place = catchUp(previous, place, world.settings, reach)
		end
		local from: vector = previous or owner.position + (shown.position - sample.position)
		place = approach(shown.position, from, place, gap - ROUNDING)
		if place ~= before then
			Blocked = contact
		end
	end

	return place
end

return Contacts
