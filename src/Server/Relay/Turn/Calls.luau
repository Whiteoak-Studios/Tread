--[[
    The front's calls on the views around each run's turns: readying them, a
    watcher's run, a shot near a viewer, its reveals, its render distance,
    and forgetting it
--]]

--!strict
--!native
local Delivery = require(script.Parent.Delivery)
local Pending = require(script.Parent.Pending)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)
local Viewers = require(script.Parent.Viewers)

-- What a viewer holds for a slot, a bit each
local SENT: number = 2 ^ 3 -- Currently sent: from the tick its reveal is first carried until its hide is
local OWN: number = 2 ^ 11 -- The viewer's own character, whose looks it is given and which it is never sent

type Key = Types.Key
type View = Types.View
type Viewer = Types.Viewer

local Views: { [Key]: View } = Store.views
local Watched: { View } = Store.watched

local acknowledge: (view: View, newest: number, mask: number, bit: number) -> () = Pending.acknowledge
local lookAgain: (view: View, slot: number, flags: number) -> number = Pending.lookAgain
local renumber: (view: View, latest: number) -> () = Pending.renumber
local revealAgain: (view: View, slot: number, flags: number) -> number = Pending.revealAgain
local enlist: (targetView: View, key: Key) -> number? = Viewers.enlist
local sweep: (index: number) -> () = Viewers.sweep
local targetOf: (target: Key) -> View? = Viewers.targetOf
local viewOf: (key: Key) -> View = Viewers.viewOf

local Calls = {}

--[[
    Readies the run's views: every viewer's, made on its first run, marked
    for a turn of its own when it has no target, each watcher its target
    already counts seen again, and every watcher no longer handed in
    watching its target taken off it
--]]

function Calls.ready(viewers: { Viewer })
	local run: number = Store.run

	for _, viewer: Viewer in viewers do
		local view: View = viewOf(viewer.key)
		if viewer.target == nil then
			view.turn = run
		end
	end

	-- Each watcher its target already counts is seen again, so only those that left stop being required
	for _, viewer: Viewer in viewers do
		local target: Key? = viewer.target
		if target ~= nil then
			local targetView: View? = targetOf(target)
			if targetView then
				local bit: number? = targetView.bits[viewer.key]
				if bit ~= nil then
					buffer.writeu32(targetView.watcherRuns, bit * 4, run)
				end
			end
		end
	end

	for index: number = #Watched, 1, -1 do
		sweep(index)
	end
end

--[[
    A watcher's run: it is one of its target's recipients, the target's
    blocks numbered past latest, the newest block its client was sent
    elsewhere, when it starts watching, 0 otherwise, and its acknowledgment
    counts for the target's blocks it was sent. Nil when the target runs no
    turn of its own this run, false when it already has all the watchers it
    takes, and true once the watcher is one of its recipients
--]]

function Calls.watch(viewer: Viewer, target: Key, latest: number): boolean?
	local targetView: View? = targetOf(target)
	if not targetView then
		return nil
	end

	local key: Key = viewer.key
	local held: number? = targetView.bits[key]
	local bit: number

	if held then
		bit = held
	else
		local given: number? = enlist(targetView, key)
		if given == nil then
			return false
		end

		bit = given
	end

	renumber(targetView, latest)
	buffer.writeu32(targetView.watcherRuns, bit * 4, Store.run)
	acknowledge(targetView, viewer.acknowledged, viewer.received, 2 ^ bit)

	return true
end

--[[
    A shooter's bullet passed near a viewer, so the shooter's record goes
    to it at no less than shotNear.rate through the relay tick given, while
    the viewer is sent the shooter
--]]

function Calls.shotNear(key: Key, slot: number, through: number)
	local view: View? = Views[key]
	if view then
		buffer.writeu32(view.shotUntil, slot * 4, through)
	end
end

-- Gives a viewer a fresh pending reveal of a slot it is sent, with its record and its look in the same block
function Calls.reveal(key: Key, slot: number)
	local view: View? = Views[key]
	if view then
		buffer.writeu16(view.flags, slot * 2, revealAgain(view, slot, buffer.readu16(view.flags, slot * 2)))
		if Delivery.on then
			Delivery.forcedReveals += 1
		end
	end
end

--[[
    Makes every character a viewer is currently sent a pending reveal again,
    with its look and held item in the same block, and its own character's
    look entry too, its records going whole until a block from the run
    floor on is acknowledged
--]]

function Calls.revealAll(key: Key, floor: number)
	local view: View? = Views[key]
	if not view then
		return
	end

	view.baseFloor = floor

	for _, slot: number in view.tracked do
		local flags: number = buffer.readu16(view.flags, slot * 2)

		if bit32.btest(flags, SENT) then
			buffer.writeu16(view.flags, slot * 2, revealAgain(view, slot, flags))
			if Delivery.on then
				Delivery.forcedReveals += 1
			end
		elseif bit32.btest(flags, OWN) then
			buffer.writeu16(view.flags, slot * 2, lookAgain(view, slot, flags))
		end
	end
end

-- Keeps a viewer's render distance in studs, held to relevancy.leave, from its next turn on
function Calls.setDistance(key: Key, distance: number)
	viewOf(key).distance = math.min(distance, Store.radii.leave)
end

-- Forgets a viewer, with everything pending for it
function Calls.remove(key: Key)
	Views[key] = nil
end

return Calls
