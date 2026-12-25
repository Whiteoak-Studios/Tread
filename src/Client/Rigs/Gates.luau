--[[
    A gate over one kind of the rig pool's costly work: the requests its rigs
    make of it at their distances from the viewer, which the frame's end
    grants up to the gate's cap, and the rest wait in order
--]]

--!strict
local Types = require(script.Parent.Parent.Config.Types.Rigs)

type Entry = Types.Entry
type Gate = Types.Gate
type Rigs = Types.Rigs

local Gates = {}

-- A gate under a cap, nil to start every request at once, with no request yet
function Gates.new(cap: number?, held: boolean): Gate
	local distances: { [Entry]: number } = {}
	local ranks: { [Entry]: number } = {}

	return {
		cap = cap,
		held = held,
		waiting = {},
		waits = {},
		asked = {},
		distances = distances,
		ranks = ranks,
		fresh = {},
		order = {},

		-- Nearest first, and of two as near the one asked first
		nearer = function (a: Entry, b: Entry): boolean
			local first: number, second: number = distances[a], distances[b]
			if first ~= second then
				return first < second
			end

			return ranks[a] < ranks[b]
		end,
	}
end

-- A rig's request of a gate at its studs from the viewer, the newest distance kept when it asks again
function Gates.ask(gate: Gate, entry: Entry, distance: number)
	if gate.distances[entry] == nil then
		table.insert(gate.asked, entry)
		gate.ranks[entry] = #gate.asked
	end

	gate.distances[entry] = distance
end

-- Drops a rig's request, which the gate's next turn skips
function Gates.drop(gate: Gate, entry: Entry)
	gate.distances[entry] = nil
end

--[[
    A gate's turn at the frame's end: the requests still standing from
    frames before go first in the order they came, then the new ones
    nearest first, each granted up to the cap, and the rest wait in that
    order. A request the gate doesn't hold must be asked again each frame,
    as each pose asks again, so one no longer asked is let go
--]]

function Gates.admit(self: Rigs, gate: Gate, grant: (self: Rigs, entry: Entry) -> ())
	local cap: number? = gate.cap
	if cap == nil then
		return
	end

	local distances: { [Entry]: number } = gate.distances
	local order: { Entry } = gate.order
	for _, entry: Entry in gate.waiting do
		if distances[entry] ~= nil then
			table.insert(order, entry)
		end
	end

	local fresh: { Entry } = gate.fresh
	for _, entry: Entry in gate.asked do
		if not gate.waits[entry] and distances[entry] ~= nil then
			table.insert(fresh, entry)
		end
	end

	table.sort(fresh, gate.nearer)
	for _, entry: Entry in fresh do
		table.insert(order, entry)
	end

	table.clear(fresh)
	table.clear(gate.asked)
	table.clear(gate.ranks)
	table.clear(gate.waiting)
	table.clear(gate.waits)
	if not gate.held then
		table.clear(distances)
	end

	for index: number, entry: Entry in order do
		if index <= cap then
			distances[entry] = nil
			grant(self, entry)
		else
			table.insert(gate.waiting, entry)
			gate.waits[entry] = true
		end
	end

	table.clear(order)
end

return Gates
