--[[
    A slot's rig taken out of its live poses: a dying one ragdolled or laid
    down as its body and re-keyed to the body's slot, or one frozen where it
    stands while anti-ESP hides its player
--]]

--!strict
local Deaths = {}

local Animate = require(script.Parent.Animate)
local Entries = require(script.Parent.Entries)
local Gates = require(script.Parent.Gates)
local Ragdoll = require(script.Parent.Ragdoll)
local Turns = require(script.Parent.Turns)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

-- The track speed a rig holds its pose at: a dying one while its ragdoll waits for the frame's end, and a frozen one
local HELD: number = 0

type Animated = Animate.Animated
type Bodies = Types.Bodies
type Entry = Types.Entry
type Gate = Types.Gate
type Rigs = Types.Rigs

-- The part a joint turns, the one its second attachment sits on
local function partOf(joint: AnimationConstraint): BasePart
	return (joint.Attachment1 :: Attachment).Parent :: BasePart
end

--[[
    Ragdolls a dying slot's rig, re-keyed to its body's slot: its tracks
    stop at once and its joints go limp under the bodies settings, pushed
    along the death's attack direction, none for a death with no push.
    Under perFrame.ragdolls the rig holds its pose until the frame's end
    starts its ragdoll, nearest first. The local player's own rig shows on
    this screen again as a body, and its first-person copy goes back to
    the pool

    @ body | the body's slot, which the rig is drawn for from now on
    @ push | the attack's direction, nil for no push
--]]

function Deaths.ragdoll(self: Rigs, slot: number, body: number, push: vector?)
	local entry: Entry = self:_entry(slot, "ragdoll")
	if entry.body or entry.dying then
		error(`Slot {slot}'s rig is already a ragdoll`, 2)
	end

	Entries.checkSlot(body, "ragdoll")
	if body ~= slot and self._slots[body] then
		error(`Slot {body} already has a rig, so slot {slot}'s body can't take its rig`, 2)
	end

	self:_rekey(entry, slot, body)
	entry.push = push

	local ragdolls: Gate = self._ragdolls
	if ragdolls.cap == nil then
		self:_start(entry)
		return
	end

	entry.dying = true

	local animated: Animated? = entry.animated
	if animated then
		Animate.speed(animated, HELD)
	end

	Gates.ask(ragdolls, entry, entry.distance)
end

--[[
    Starts a dying rig's ragdoll, once any move still waiting has put its
    root where it was posed: its tracks stop, and its joints go limp under
    the bodies settings with the push its death carried
--]]

function Deaths._start(self: Rigs, entry: Entry)
	if entry.queued then
		self:_move()
	end

	entry.dying = false

	if not entry.drawn then
		entry.drawn = true
		entry.rig.Parent = self._folder
	end

	local animated: Animated? = entry.animated
	if animated then
		Animate.stop(animated)
		Animate.release(animated)
		entry.animated = nil
	end

	local bodies: Bodies = self._settings.bodies
	local torso: BasePart = partOf(entry.joints.Waist)
	entry.body = Ragdoll.start(entry.rig, entry.joints, torso, bodies, Ragdoll.push(entry.push, bodies))
	entry.push = nil
end

--[[
    Lays a dying slot's rig down as its body, re-keyed to the body's slot
    with no ragdoll, for a client too far from the death or reached too
    late: its tracks stop at once, so its next pose plays the lying clip
    from the start, and it stays a drawn rig posed like any other. The
    local player's own rig shows on this screen again as a body, and its
    first-person copy goes back to the pool

    @ body | the body's slot, which the rig is drawn for from now on
--]]

function Deaths.lie(self: Rigs, slot: number, body: number)
	local entry: Entry = self:_entry(slot, "lie")
	if entry.body or entry.dying then
		error(`Slot {slot}'s rig is already a ragdoll`, 2)
	end

	Entries.checkSlot(body, "lie")
	if body ~= slot and self._slots[body] then
		error(`Slot {body} already has a rig, so slot {slot}'s body can't take its rig`, 2)
	end

	self:_rekey(entry, slot, body)

	local animated: Animated? = entry.animated
	if animated then
		Animate.stop(animated)
	end
end

--[[
    Keys a dying slot's rig to its body's slot, a body no longer the local
    player's own, the spectated target, outlined or frozen, with no kick,
    head offset or request waiting for the frame's end
--]]

function Deaths._rekey(self: Rigs, entry: Entry, slot: number, body: number)
	self:_forgo(entry)
	local animated: Animated? = entry.animated
	if animated then
		Turns.cancel(animated.steps)
	end
	self:_thaw(entry)

	if slot == self._own then
		self:_disown()
	elseif slot == self._watched then
		self:watch(nil)
	end

	if entry.outlined then
		entry.outlined = false

		if entry.drawn then
			entry.rig.Parent = self._folder
		end
	end

	self._slots[slot] = nil
	self._slots[body] = entry
	entry.slot = body
	Entries.settle(entry)
end

--[[
    A recycling pool refuses a freeze so the caller releases the rig.
    Otherwise the slot's rig stays in place until its next pose thaws
    it or it is released. Its
    tracks hold their pose, its layer goes unwritten and its requests
    waiting for the frame's end are dropped. Its root is written as before:
    in every frame's move with the nudge, or, lying Downed at rest, in
    none. Gives whether it is frozen. A rig out of Workspace, the local
    player's own, the spectated target's, an outlined one, a ragdoll and a
    dying one are refused and left as they were
--]]

function Deaths.freeze(self: Rigs, slot: number): boolean
	local entry: Entry = self:_entry(slot, "freeze")
	if self._recycleHidden then
		return false
	elseif entry.frozen then
		return true
	elseif not entry.drawn or entry.outlined or entry.body or entry.dying then
		return false
	elseif slot == self._own or slot == self._watched then
		return false
	end

	self:_forgo(entry)
	entry.frozen = true
	table.insert(self._frozen, entry)

	local animated: Animated? = entry.animated
	if animated then
		Turns.cancel(animated.steps)
		Animate.speed(animated, HELD)
	end

	return true
end

-- Ends a rig's freeze, leaving its tracks' speed to what its caller does with it next
function Deaths._thaw(self: Rigs, entry: Entry)
	if entry.frozen then
		entry.frozen = false
		Entries.forget(self._frozen, entry)
	end
end

return Deaths
