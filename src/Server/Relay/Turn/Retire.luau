--[[
    A worker cannot know whether its latest result was authorized.
    Keep transitions through the next hand-in, including a pending
    entry replaced before its opposite could claim room in a block.
--]]

--!strict
--!native
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Turn)

local VISIBILITY_CARRIED: number = 2 ^ 6
local LOOK_CARRIED: number = 2 ^ 8
local HELD_CARRIED: number = 2 ^ 10
local RETAIN: number = bit32.bnot(VISIBILITY_CARRIED + LOOK_CARRIED + HELD_CARRIED)

type View = Types.View

local Views: { View } = {}
local Slots: { number } = {}
local Prior: { number } = {}
local Worker: boolean = false
local First: number = 1

local Retire = {}

-- Only the remote Turn records transitions. A new run follows any rejection of its predecessor.
function Retire.begin()
	Worker = true
	table.clear(Views)
end

-- Both kinds of turn need to recover an unacknowledged entry if the
-- opposite never fits. Workers also keep the log through acceptance.
function Retire.startView()
	if not Worker then
		table.clear(Views)
	end
	First = #Views + 1
end

function Retire.before(view: View, slot: number, flags: number)
	local index: number = #Views + 1
	Views[index] = view
	Slots[index] = slot
	Prior[index] = bit32.band(flags, RETAIN)
end

-- Nothing opposite went out. Keep the previous obligation for the next
-- settle, which checks current visibility before it schedules anything.
function Retire.unplaced()
	for index: number = First, #Views do
		local flags: buffer = Views[index].flags
		local at: number = Slots[index] * 2
		if not bit32.btest(buffer.readu16(flags, at), VISIBILITY_CARRIED) then
			buffer.writeu16(flags, at, Prior[index])
		end
	end
end

-- Keep first carries too. A later retry of an accepted entry already has its correct sent bit.
function Retire.note(view: View, slot: number, flags: number)
	if Worker and not bit32.btest(flags, VISIBILITY_CARRIED) then
		Retire.before(view, slot, flags)
	end
end

-- The rejected sequences stay spent. Remove both the acknowledgment and watcher debt before
-- the sweep or any new receipt, so neither can discharge a rejected entry or promote a base.
function Retire.reject(run: number)
	if Store.run ~= run then
		return
	end

	-- Undo a carry first, then restore any pending entry that it replaced. A retry must
	-- earn a fresh receipt. No sequence from the overwritten interval may clear it.
	for index: number = #Views, 1, -1 do
		buffer.writeu16(Views[index].flags, Slots[index] * 2, Prior[index])
	end

	for _, view: View in Store.views do
		-- The last rejected band tick may have spent the final stationary repeat.
		-- Requeue one current sample under the usual visibility and room checks.
		-- No floor promotion, old payload or new privilege travels with it.
		for _, slot: number in view.tracked do
			local at: number = slot * 4
			if buffer.readu32(view.lastRecord, at) == Store.runTick then
				buffer.writeu8(view.repeats, slot, math.max(1, buffer.readu8(view.repeats, slot)))
				buffer.writef32(view.aim, at, math.max(1, buffer.readf32(view.aim, at)))
			end
		end
		for at: number = 0, buffer.len(view.ringRuns) - 4, 4 do
			if buffer.readu32(view.ringRuns, at) == run then
				buffer.writeu32(view.ringSequences, at, 0)
				buffer.writeu32(view.ringOwed, at, 0)
			end
		end
		view.baseFloor = run + 1
	end
end

return Retire
