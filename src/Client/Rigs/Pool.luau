--[[
    The rig pool's slots: a rig checked out for a slot and dressed with its
    look, its held item, the owner's first-person copy beside it, each given
    back to the pool, and the spare rigs built ahead of a checkout
--]]

--!strict
local Pool = {}

local Animate = require(script.Parent.Animate)
local Entries = require(script.Parent.Entries)
local Gates = require(script.Parent.Gates)
local Ragdoll = require(script.Parent.Ragdoll)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local WORLD_RIG: boolean = false -- The dress hook's copy flag for a world rig, the body other viewers see
local FIRST_PERSON: boolean = true -- Its flag for the owner's copy, which leaves off what the copy never shows

type Animated = Animate.Animated
type Entry = Types.Entry
type Held = Types.Held
type Outfit = Types.Outfit
type Rigs = Types.Rigs
type Settings = Types.Settings

local Thrown: string = "" -- The last world rig's hook error, with its stack, which checkout raises again

-- Runs where a rig hook raised an error for the owner's first-person copy, so its warning keeps the hook's stack
local function warnCopy(message: unknown)
	local stack: string = debug.traceback(tostring(message), 2)
	warn(`A rig hook threw for the first-person copy, and its world rig carried on without it: {stack}`)
end

-- Runs where an undress hook raised an error on a rig whose dress threw, so its warning keeps the hook's stack
local function warnUndress(message: unknown)
	local stack: string = debug.traceback(tostring(message), 2)
	warn(`A rig's undress hook threw after its dress hook did, so the rig was destroyed: {stack}`)
end

-- Keeps the error a world rig's hook raised with the stack that raised it, taken before the stack unwinds
local function keep(message: unknown)
	Thrown = debug.traceback(tostring(message), 2)
end

-- Takes a rig's look off and puts a new one on
local function restyle(settings: Settings, rig: Model, outfit: Outfit, copy: boolean)
	settings.undress(rig)
	settings.dress(rig, outfit, copy)
end

--[[
    A rig dressed for a slot with the slot's look: one back from the pool,
    or a new clone of the template when the pool is empty. It stays out of
    Workspace until its first pose draws it. The local player's own rig is
    hidden on this screen, and a second rig from the pool comes out with it
    as its first-person copy. A dress hook that throws gives the rig back
    and raises its error again, with the hook's stack

    @ own | whether the slot is the local player's own
--]]

function Pool.checkout(self: Rigs, slot: number, outfit: Outfit, own: boolean?): Model
	Entries.checkSlot(slot, "checkout")
	if self._slots[slot] then
		error(`Slot {slot} already has a rig checked out`, 2)
	elseif type(outfit) ~= "table" then
		error(`Rigs.checkout takes the slot's look as a table, not a {typeof(outfit)}`, 2)
	elseif own and self._own ~= nil then
		error(`Slot {self._own}'s rig is already the local player's own, so slot {slot}'s can't be`, 2)
	end

	local entry: Entry = table.remove(self._pool) or self:_build()
	local dressed: boolean = xpcall(self._settings.dress, keep, entry.rig, outfit, WORLD_RIG)
	if not dressed then
		self:_giveBack(entry)
		error(Thrown, 0)
	end

	entry.slot = slot
	self._slots[slot] = entry

	if own then
		local copy: Entry? = self:_take(outfit)
		self._own = slot
		self._copy = copy
		self._firstPerson:build(entry.rig, copy)
	end

	return entry.rig
end

--[[
    The local player's first-person copy, a rig from the pool dressed with
    their look as the copy and held apart from every slot, so its markers
    reach nobody. A dress hook that throws is warned, and gives the rig back
    with no copy
--]]

function Pool._take(self: Rigs, outfit: Outfit): Entry?
	local entry: Entry = table.remove(self._pool) or self:_build()
	local dressed: boolean = xpcall(self._settings.dress, warnCopy, entry.rig, outfit, FIRST_PERSON)
	if not dressed then
		self:_giveBack(entry)
		return nil
	end

	return entry
end

--[[
    Gives back a rig whose dress hook threw before any slot held it:
    undressed under its own guard and pooled, or, when its undress throws
    too, destroyed and dropped from the pool's rigs
--]]

function Pool._giveBack(self: Rigs, entry: Entry)
	local undressed: boolean = xpcall(self._settings.undress, warnUndress, entry.rig)
	if undressed then
		table.insert(self._pool, entry)
		return
	end

	local animated: Animated? = entry.animated
	if animated then
		Animate.release(animated)
	end

	Entries.forget(self._rigs, entry)
	entry.rig:Destroy()
end

-- A slot's checked-out rig, erroring from the caller of the member named when the slot has none
function Pool._entry(self: Rigs, slot: number, member: string): Entry
	local entry: Entry? = self._slots[slot]
	if not entry then
		error(`Rigs.{member} takes a slot with a rig checked out, not {slot}`, 3)
	end

	return entry
end

--[[
    Puts a new look on a slot's rig, the old one taken off first, and on
    the local player's own first-person copy too, each of their parts then
    hidden on this screen as before, as are the spectated target's
--]]

function Pool.dress(self: Rigs, slot: number, outfit: Outfit)
	local entry: Entry = self:_entry(slot, "dress")
	if type(outfit) ~= "table" then
		error(`Rigs.dress takes the slot's look as a table, not a {typeof(outfit)}`, 2)
	end

	local settings: Settings = self._settings
	restyle(settings, entry.rig, outfit, WORLD_RIG)

	if slot == self._own then
		local copy: Entry? = self._copy
		if copy then
			self._firstPerson:shadow(nil) -- Keep the caster out of the game's hooks
			xpcall(restyle, warnCopy, settings, copy.rig, outfit, FIRST_PERSON)
		end

		self._firstPerson:refresh()
	elseif slot == self._watched then
		self._firstPerson:refresh()
	end
end

-- A hook can throw after attaching the item. Only a successful clear can rule out a tool left on the rig.
local function equip(settings: Settings, entry: Entry, held: Held?)
	entry.holding = true
	settings.hold(entry.rig, held)
	entry.holding = held ~= nil
end

--[[
    Puts the held item a slot's held-item fields name on its rig, or clears
    the hands with nil, and on the local player's own first-person copy
    too, each of their parts then hidden on this screen as before, as are
    the spectated target's
--]]

function Pool.hold(self: Rigs, slot: number, held: Held?)
	local entry: Entry = self:_entry(slot, "hold")
	local settings: Settings = self._settings
	equip(settings, entry, held)

	if slot == self._own then
		local copy: Entry? = self._copy
		if copy then
			self._firstPerson:shadow(nil)
			xpcall(equip, warnCopy, settings, copy, held)
		end

		self._firstPerson:refresh()
	elseif slot == self._watched then
		self._firstPerson:refresh()
	end
end

--[[
    Undresses a slot's rig and gives it back to the pool, its held item
    cleared first, and the local player's own first-person copy with it. A
    rig that ragdolled is a body, which leaves the pool, so it is destroyed
    instead
--]]

function Pool.release(self: Rigs, slot: number)
	local entry: Entry = self:_entry(slot, "release")
	if slot == self._own then
		self:_disown()
	elseif slot == self._watched then
		self:watch(nil)
	end

	self._slots[slot] = nil
	entry.slot = nil
	self:_put(entry)
end

--[[
    Ends the local player's own rig as their own: both their rigs shown on
    this screen again, as the pool and a body need them, and the copy back
    in the pool, its hooks under their own guard
--]]

function Pool._disown(self: Rigs)
	self._own = nil
	self._eased = nil
	self._firstPerson:release()

	local copy: Entry? = self._copy
	if copy then
		self._copy = nil
		xpcall(self._put, warnCopy, self, copy)
	end
end

-- Called under a guard so a bad game hook cannot leave a pooled model with somebody else's equipment
local function strip(settings: Settings, entry: Entry)
	if entry.holding then
		settings.hold(entry.rig, nil)
		entry.holding = false
	end

	settings.undress(entry.rig)
end

--[[
    Stops, clears and undresses a rig no slot holds any more, then pools
    it, or destroys it once it is a body. Its requests waiting for the
    frame's end are dropped and its freeze ends, so a rig whose ragdoll
    waited, or a frozen one, goes back to the pool as any other
--]]

function Pool._put(self: Rigs, entry: Entry)
	local settings: Settings = self._settings
	self:_forgo(entry)
	self:_thaw(entry)
	if entry.queued then
		Entries.forget(self._queued, entry)
		entry.queued = false
	end
	entry.stepping = nil

	-- Clear the old placement even if the next slot has identical feet and facing. It may be a copy, or lying.
	entry.placed = nil
	entry.raised = nil
	entry.lifts = false

	if self._recycleHidden then
		entry.rig.Parent = nil
	end

	entry.dying = false
	entry.admitted = false
	entry.state = nil
	entry.sleeping = nil
	entry.push = nil

	local animated: Animated? = entry.animated
	if animated then
		Animate.stop(animated)
	end

	local clean: boolean = xpcall(strip, keep, settings, entry)
	Entries.settle(entry)

	local body: Ragdoll.Body? = entry.body
	if body or not clean then
		if body then
			Ragdoll.stop(body)
		end
		if animated then
			Animate.release(animated)
		end
		Entries.forget(self._rigs, entry)
		entry.rig:Destroy()
		if not clean then
			error(Thrown, 0)
		end

		return
	end

	entry.rig.Parent = nil
	entry.drawn = false
	entry.outlined = false
	table.insert(self._pool, entry)
end

-- Drops every request a rig has waiting for the frame's end
function Pool._forgo(self: Rigs, entry: Entry)
	Gates.drop(self._switches, entry)
	Gates.drop(self._draws, entry)
	Gates.drop(self._ragdolls, entry)
end

-- Builds the pool toward its spare rigs, up to perFrame.builds a frame
function Pool._stock(self: Rigs)
	local spare: number? = self._spare
	if spare == nil then
		return
	end

	local missing: number = spare - #self._pool
	local builds: number? = self._builds
	if builds then
		missing = math.min(missing, builds)
	end

	for _ = 1, missing do
		table.insert(self._pool, self:_build())
	end
end

return Pool
