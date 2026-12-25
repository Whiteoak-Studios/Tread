--[[
    A death as the server sends it: the dying slot's rig turned into its
    body's, ragdolled near and in time or laid down at once otherwise, and
    the local player's own body ended
--]]

--!strict
local Deaths = {}

local Callbacks = require(script.Parent.Callbacks)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Interpolate = require(script.Parent.Interpolate)
local Predict = require(script.Parent.Predict)
local Record = require(script.Parent.Parent.Codec.Record)
local RigsTypes = require(script.Parent.Config.Types.Rigs)
local State = require(script.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Types)

type Self = ClientTypes.Client
type Slot = Types.Slot
type StepState = State.State
type Watch = ClientTypes.Watch

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire

--[[
    Takes a death message as Volt's Death sends it. A rig out for the dying
    slot becomes its body's, keyed to the body's slot, and a death of the
    local player's own character ends its body
--]]

function Deaths._death(self: Self, character: number, body: number, pushX: number, pushY: number, pushZ: number)
	if self._refused then
		return
	end

	local slot: number, bodySlot: number, push: vector, age: number =
		Interpolate.death(character, body, pushX, pushY, pushZ)
	local _, bodyGeneration: number = Record.split(body)
	local dying: Slot? = self._rigged[slot]

	if dying and self._deaths[slot] == nil then
		-- A body its own reveal drew before the death came gives its rig back for the one that died, which would
		-- otherwise stay out with nothing to pose it
		if bodySlot ~= slot and self._rigged[bodySlot] then
			self:_despawn(bodySlot)
		end

		self:_bury(dying, slot, bodySlot, bodyGeneration, push, age)
	end

	local watching: Watch? = self._watching
	if watching and slot == watching.slot then
		watching.died = true
	end

	if slot == self._own then
		self:_leave()
	end
end

--[[
    Turns a dying slot's rig into its body's, keyed to the body's slot: a
    ragdoll pushed along the death's attack for a client within
    bodies.radius of where it was drawn, which the death reached within
    bodies.late of its newest record, and otherwise laid down at once where
    it was drawn. The owner's own body and a spectated target are drawn
    from states the server sends live, so their deaths are never late

    @ age | seconds since the dying life's newest record, by the clock's estimate
--]]

function Deaths._bury(
	self: Self,
	dying: Slot,
	slot: number,
	body: number,
	generation: number,
	push: vector,
	age: number
)
	local watching: Watch? = self._watching
	local from: StepState? = self._states[slot]
	local late: number = age

	if slot == self._own then
		from = Predict.state()
		late = 0
	elseif watching and slot == watching.slot then
		from = nil
		if watching.states > 0 then
			from = watching.drawn
		end
		late = 0
	end

	-- A newly checked-out rig can still be at another player's last position. Until its first draw, leave
	-- the body out of Workspace and let the body's own record place it, even when the death arrived on time.
	local rigs: RigsTypes.Rigs = self._rigs
	if not rigs:placeOf(slot) then
		from = nil
	end

	local distance: number = math.huge
	if from then
		distance = vector.magnitude(from.position - self._eye)
	end

	local model: Model = self._models[slot]
	local told: boolean = self._kept[slot] == nil
	local ragdolls: boolean = from ~= nil and distance <= self._radius and late <= self._late

	if ragdolls then
		rigs:ragdoll(slot, body, push)
	else
		rigs:lie(slot, body)
	end

	self:_forget(slot)

	local lying: Slot = { id = body, kind = "Body", player = nil, withheld = false }
	self._rigged[body] = lying
	self._models[body] = model
	self._deaths[body] = generation

	-- A body laid down is posed with every other rig, lying where the dying rig was drawn until its own records come
	if not ragdolls then
		table.insert(self._posed, body)

		local state: StepState = self._states[body] or State.new()
		self._states[body] = state

		if from then
			State.copy(from, state)
			Interpolate.lying(state)
			rigs:pose(body, state, distance, 0)
		end
	end

	-- A kept rig that dies before its reveal's first pose never told its spawn, so its hide's despawn stands
	if told then
		fire(self._despawned, dying)
	end

	fire(self._spawned, lying, model)
end

return Deaths
