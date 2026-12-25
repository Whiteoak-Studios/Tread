--[[
    Every slot's rig taken out of the pool and put back: a reveal's spawn, a
    hide's despawn or frozen body, and the looks and held items each rig
    and frozen body is dressed in
--]]

--!strict
local Spawns = {}

local Block = require(script.Parent.Parent.Codec.Block)
local Callbacks = require(script.Parent.Callbacks)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Contacts = require(script.Parent.Predict.Contacts)
local Interpolate = require(script.Parent.Interpolate)
local Predict = require(script.Parent.Predict)
local RigsTypes = require(script.Parent.Config.Types.Rigs)
local State = require(script.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Types)

type Kind = Block.Kind
type Self = ClientTypes.Client
type Slot = Types.Slot
type Values = State.Values
type Watch = ClientTypes.Watch

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire
local warnHook: (message: unknown) -> () = Callbacks.warnHook

--[[
    Draws a slot a reveal starts: a rig out with its look and held item and
    the spawn told, or, for a slot that already has one, as after a change
    of kind or a death, the kind kept and nothing told again
--]]

function Spawns._reveal(self: Self, slot: number, kind: Kind, player: Player?, outfit: Values, held: Values?)
	local drawn: Slot? = self._rigged[slot]
	if drawn then
		drawn.kind = kind
		return
	end

	self:_spawn(slot, kind, player, outfit, held)
end

--[[
    Takes a rig out of the pool for a slot, dressed and holding its item,
    and tells the spawn. The local player's own rig comes out with its
    first-person copy, and is hidden on their screen. A dress hook that
    throws leaves the slot with no rig, so its next reveal tries again. A
    slot whose frozen body still stands takes that rig back as it is, and
    its spawn waits for the frame whose pose moves it. While a playback
    runs no live rig comes out, and its end draws again every live stretch
    still open
--]]

function Spawns._spawn(self: Self, slot: number, kind: Kind, player: Player?, outfit: Values, held: Values?)
	if self._playback then
		return
	end

	local kept: Model? = self._kept[slot]
	local rig: Model? = kept or self:_take(slot, outfit, held)
	if not rig then
		return
	end

	local drawn: Slot = { id = slot, kind = kind, player = player, withheld = Interpolate.isWithheld(slot) }
	self._rigged[slot] = drawn
	self._models[slot] = rig
	table.insert(self._posed, slot)

	if slot ~= self._own then
		self._states[slot] = self._states[slot] or State.new()
		Contacts.show(slot, self._states[slot])
	end

	if not kept then
		fire(self._spawned, drawn, rig)
	end
end

-- A rig out of the pool for a slot, dressed and holding its item, or nil when its dress hook threw
function Spawns._take(self: Self, slot: number, outfit: Values, held: Values?): Model?
	local rigs: RigsTypes.Rigs = self._rigs
	local own: boolean = slot == self._own
	local checked: boolean, rig: Model? = xpcall(rigs.checkout, warnHook, rigs, slot, outfit, own)
	if not checked or not rig then
		return nil
	end

	if held then
		xpcall(rigs.hold, warnHook, rigs, slot, held)
	end

	return rig
end

-- Drops a slot's rig from what the handle draws and keeps, leaving the pool's own bookkeeping to its caller
function Spawns._forget(self: Self, slot: number)
	Contacts.hide(self._states[slot], self._bodies)
	self._rigged[slot] = nil
	self._models[slot] = nil
	self._deaths[slot] = nil
	self._outlined[slot] = nil
	self._kept[slot] = nil
	self._stands[slot] = nil

	local watching: Watch? = self._watching
	if watching and slot == watching.slot then
		watching.rig = nil
	end

	local posed: { number } = self._posed
	local index: number? = table.find(posed, slot)
	if index then
		posed[index] = posed[#posed]
		table.remove(posed)
	end
end

--[[
    Puts a slot's rig back in the pool, a ragdoll's destroyed, and tells
    the despawn. A kept rig goes back untold, a frozen body's or one its
    reveal took back that no pose has reached, since the hide that froze
    it told its despawn. A slot with no rig out changes nothing
--]]

function Spawns._despawn(self: Self, slot: number)
	local drawn: Slot? = self._rigged[slot]
	local kept: boolean = self._kept[slot] ~= nil
	if not drawn and not kept then
		return
	end

	local rigs: RigsTypes.Rigs = self._rigs
	xpcall(rigs.release, warnHook, rigs, slot)
	self:_forget(slot)

	if drawn and not kept then
		fire(self._despawned, drawn)
	end
end

--[[
    Ends a slot's stretch as the interpolation tells it. A recycling pool
    returns hidden rigs at once. Otherwise a culled player stays in Workspace,
    frozen: the slot is forgotten, its rig and place kept, and the despawn
    told, unless that rig was kept already and no pose had reached it,
    which tells nothing. While the client spectates, or when the pool has
    no place for the rig or refuses it, it goes back to the pool like any
    other, as does a frozen body told ended

    @ frozen | whether the stretch was a player's that a hide anti-ESP made ended
--]]

function Spawns._hide(self: Self, slot: number, frozen: boolean)
	local drawn: Slot? = self._rigged[slot]
	local rigs: RigsTypes.Rigs = self._rigs

	-- Where the rig stands comes from the pool, in the world, since the slot's drawn state is in its platform's space
	-- on a frame whose pose found no copy to stand it on
	local place: vector? = nil
	if frozen and drawn and drawn.kind == "Player" and not self._watching then
		place = self._stands[slot] or rigs:placeOf(slot)
	end

	if not drawn or not place or not rigs:freeze(slot) then
		self:_despawn(slot)
		return
	end

	local model: Model = self._models[slot]
	local told: boolean = self._kept[slot] == nil
	self:_forget(slot)
	self._kept[slot] = model
	self._stands[slot] = place

	if told then
		fire(self._despawned, drawn)
	end
end

-- A slot's new look on its rig, a frozen body's too, kept for the local player's own rig until its body has one
function Spawns._dress(self: Self, slot: number, outfit: Values)
	if slot == self._own then
		self._outfit = outfit
	end

	-- The pool dresses the local player's own first-person copy with their world rig
	if self._rigged[slot] or self._kept[slot] then
		local rigs: RigsTypes.Rigs = self._rigs
		xpcall(rigs.dress, warnHook, rigs, slot, outfit)
	end
end

--[[
    A slot's new held item on its rig, a frozen body's too, nil for none,
    kept for the local player's own rig as its look is, and handed to the
    owner's prediction, whose rules read the item its body holds
--]]

function Spawns._hold(self: Self, slot: number, held: Values?)
	if slot == self._own then
		self._held = held
		Predict.hold(held)
	end

	-- The pool puts it in the local player's own first-person copy's hands too
	if self._rigged[slot] or self._kept[slot] then
		local rigs: RigsTypes.Rigs = self._rigs
		xpcall(rigs.hold, warnHook, rigs, slot, held)
	end
end

return Spawns
