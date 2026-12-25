--[[
    Changes made inside a hold change nothing until the release, which
    makes them in arrival order, as if made after the round's asks, and the
    held side then keeps its plain twin's answers through every step after
--]]

--!strict
local HeldScene = require("../../Fixtures/AntiEsp/HeldScene")
local Twins = require("../../Fixtures/AntiEsp/Twins")

local SLICE: number = 60 -- Seconds a full slice may take, so neither side's tests run out on a loaded machine
local LYING_SHARE: number = SLICE -- The whole slice, so each slice tests its sleepers first in one order
local STARVED: number = 0 -- A slice with no time to test anything
local RED: number = HeldScene.red
local BLUE: number = HeldScene.blue
local BITS: number = 8 -- A byte's, each one slot's answer in a viewer's row

-- The answers' kinds
local FREE: number = 0
local PLAYER: number = 1
local LYING: number = 2
local NPC: number = 3

-- What the wall answers: no ray blocked, every ray blocked, or some by where they end
local OPEN: number = Twins.open
local SOLID: number = Twins.solid
local PATTERN: number = Twins.pattern

-- The steps before the hold and after it, each its wall, its pattern's offset, its slice's delay and budget
local BEFORE: { { number } } = {
	{ OPEN, 0, 0.1, SLICE },
	{ PATTERN, 1, 0.1, SLICE },
	{ SOLID, 0, 0.6, SLICE },
	{ PATTERN, 3, 0.1, SLICE },
	{ SOLID, 0, 0.2, STARVED },
}
local AFTER: { { number } } = {
	{ PATTERN, 2, 0.1, SLICE },
	{ SOLID, 0, 0.2, SLICE },
	{ OPEN, 0, 0.6, SLICE },
	{ PATTERN, 4, 0.1, SLICE },
}

local sameRays: (rays: { any }, others: { any }) -> boolean = Twins.sameRays

type Change = HeldScene.Change
type Scene = HeldScene.Scene
type Side = Twins.Side

--[[
    The answers' three buffers as one string, to tell whether two takes
    gave the same
--]]

local function bytesOf(answers: any): string
	local kinds: string = buffer.tostring(answers.kinds)
	local teams: string = buffer.tostring(answers.teams)
	local visible: string = buffer.tostring(answers.visible)

	return `{kinds}{teams}{visible}`
end

return function (): (boolean, string | nil)
	local scene: Scene = HeldScene.new(LYING_SHARE)
	local walls: Twins.Walls = scene.walls
	local held: Side = scene.held
	local plain: Side = scene.plain
	local asked: { number } = scene.asked

	--[[
	    Each viewer's asks in the walk's order, every answer kept in that
	    order
	--]]

	local function ask(built: Side, slots: { number }): { boolean }
		local answers: { boolean } = {}

		for _, viewer: any in built.viewers do
			for _, slot: number in slots do
				if slot ~= viewer.slot then
					table.insert(answers, built.AntiEsp.isHidden(viewer, slot))
				end
			end
		end

		return answers
	end

	--[[
	    Every reason anti-ESP gives a viewer and slot, in one string
	--]]

	local function reasonsOf(built: Side, slots: { number }): string
		local reasons: { string } = {}

		for _, viewer: any in built.viewers do
			for _, slot: number in slots do
				table.insert(reasons, built.AntiEsp.reason(viewer.key, slot))
			end
		end

		return table.concat(reasons, " ")
	end

	--[[
	    One step on both sides: its wall, a slice, then a run, with whatever
	    differs between them named
	--]]

	local function step(entry: { number }, now: number, slots: { number }): string?
		walls.mode = entry[1]
		walls.offset = entry[2]

		for _, built: Side in { held, plain } do
			built.harness:slice(now, entry[4])
		end

		if not sameRays(held.harness.rays, plain.harness.rays) then
			return "a slice cast other rays"
		end

		local heldAnswers: { boolean } = ask(held, slots)
		local plainAnswers: { boolean } = ask(plain, slots)

		for index: number, hidden: boolean in heldAnswers do
			if plainAnswers[index] ~= hidden then
				return `ask {index} answered hidden {hidden} against {plainAnswers[index]}`
			end
		end

		return nil
	end

	local now: number = 0
	for index: number, entry: { number } in BEFORE do
		now += entry[3]

		local differed: string? = step(entry, now, asked)
		if differed then
			return false, `Before the hold, step {index}: {differed}`
		end
	end

	-- The round's answers, taken at its start, and every reason as it stands
	local answers: any = held.AntiEsp.answers(held.viewers)
	local before: string = bytesOf(answers)
	local reasons: string = reasonsOf(held, asked)

	held.AntiEsp.hold()

	local second: any = held.viewers[2]

	-- Each change the scene makes, in its order, none of which may show until the release
	local changes: { Change } = scene.changes

	for _, change: Change in changes do
		change.run(held)

		answers = held.AntiEsp.answers(held.viewers)
		if bytesOf(answers) ~= before then
			return false, `Inside the hold, {change.name} changed the answers`
		elseif reasonsOf(held, asked) ~= reasons then
			return false, `Inside the hold, {change.name} changed a reason`
		end
	end

	local fresh: number = held.fresh :: number
	local withFresh: { number } = table.clone(asked)
	table.insert(withFresh, fresh)

	-- The round's asks, replayed inside the hold, give the answers taken at its start, which still hold after them
	local replayed: { boolean } = {}
	local place: number = 0
	local rowBytes: number = buffer.len(answers.visible) // #held.viewers

	for row: number, viewer: any in held.viewers do
		for _, slot: number in withFresh do
			if slot == viewer.slot then
				continue
			end

			local hidden: boolean = held.AntiEsp.isHidden(viewer, slot)
			table.insert(replayed, hidden)
			place += 1

			local kind: number = buffer.readu8(answers.kinds, slot)
			local own: number? = viewer.slot
			local teammate: boolean = kind == PLAYER
				and own ~= nil
				and buffer.readf64(answers.teams, own * 8) == buffer.readf64(answers.teams, slot * 8)
			local byte: number = buffer.readu8(answers.visible, (row - 1) * rowBytes + slot // BITS)
			local shown: boolean = kind == FREE
				or kind == NPC
				or teammate
				or bit32.btest(byte, bit32.lshift(1, slot % BITS))

			if hidden == shown then
				return false, `The replayed ask {place}, {viewer.key.Name} about slot {slot}, differed from its answer`
			end
		end
	end

	if bytesOf(held.AntiEsp.answers(held.viewers)) ~= before then
		return false, "The replayed asks changed the answers inside the hold"
	end

	-- Without a hold the same asks come first, then the same changes, each made at once
	local plainAnswers: { boolean } = ask(plain, withFresh)
	for index: number, hidden: boolean in replayed do
		if plainAnswers[index] ~= hidden then
			return false, `The held side's replayed ask {index} answered hidden {hidden} against the plain side's`
		end
	end

	for _, change: Change in changes do
		change.run(plain)
	end

	if plain.fresh ~= fresh then
		return false, `The body made inside the hold took slot {fresh}, and on the plain side {plain.fresh}`
	elseif bytesOf(plain.AntiEsp.answers(plain.viewers)) == before then
		return false, "The changes made with no hold out changed nothing at once"
	end

	held.AntiEsp.release()

	-- The release made the changes in order: the last team given counts, and a team stays with the life it was for
	answers = held.AntiEsp.answers(held.viewers)

	--[[
	    The team the answers give a slot, nil for none
	--]]

	local function teamOf(slot: number): number?
		local team: number = buffer.readf64(answers.teams, slot * 8)
		if team ~= team then
			return nil
		end

		return team
	end

	if teamOf(held.slots.Enemy) ~= BLUE or teamOf(held.slots.Mate) ~= nil then
		return false, "The release lost the order of the teams given inside the hold"
	elseif teamOf(held.slots.Changing) ~= nil or teamOf(held.slots.Reborn) ~= RED then
		return false, "A team given inside the hold went to another life than the one it was given for"
	elseif
		buffer.readu8(answers.kinds, held.slots.Napper) ~= LYING or buffer.readu8(answers.kinds, fresh) ~= PLAYER
	then
		return false, "The release didn't make the slot table's changes"
	elseif buffer.readu8(answers.kinds, held.slots.Doomed) ~= FREE then
		return false, "The released body's slot wasn't free after the release"
	elseif held.AntiEsp.reason(second.key, held.slots.Mate) ~= "Untested" then
		return false, "The viewer that left inside the hold kept its pairs past the release"
	end

	--[[
	    Both sides keeping the same: every answer, reason and count, or what
	    differed, named for when
	--]]

	local function same(when: string): string?
		if bytesOf(held.AntiEsp.answers(held.viewers)) ~= bytesOf(plain.AntiEsp.answers(plain.viewers)) then
			return `{when}, the answers differed`
		elseif reasonsOf(held, withFresh) ~= reasonsOf(plain, withFresh) then
			return `{when}, a reason differed`
		end

		local tests: number, hidden: number, failOpens: number = held.AntiEsp.counts()
		local plainTests: number, plainHidden: number, plainFailOpens: number = plain.AntiEsp.counts()
		local lying: number, waiting: number = held.AntiEsp.lying()
		local plainLying: number, plainWaiting: number = plain.AntiEsp.lying()

		if tests ~= plainTests or hidden ~= plainHidden or failOpens ~= plainFailOpens then
			return `{when}, the counts were {tests}, {hidden}, {failOpens} against {plainTests}, {plainHidden}, {plainFailOpens}`
		elseif lying ~= plainLying or waiting ~= plainWaiting then
			return `{when}, the lying counts were {lying} and {waiting} against {plainLying} and {plainWaiting}`
		end

		return nil
	end

	local differed: string? = same("After the release")
	if differed then
		return false, differed
	end

	for index: number, entry: { number } in AFTER do
		now += entry[3]

		differed = step(entry, now, withFresh) or same(`After step {index} past the release`)
		if differed then
			return false, `After the release, step {index}: {differed}`
		end
	end

	return true, nil
end
