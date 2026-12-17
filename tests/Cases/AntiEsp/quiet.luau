--[[
    Through seeded runs, slices and holds, a side that marks each quiet ask
    through AntiEsp.asked and asks the rest ends every step as a twin that
    asks them all does, with every changing ask asked
--]]

--!strict
local Environment = require("../../Environment")
local QuietScene = require("../../Fixtures/AntiEsp/QuietScene")
local Twins = require("../../Fixtures/AntiEsp/Twins")

local CONSTANTS: string = "src/Constants.luau"
local STEPS: number = 240
local EVENTS: number = QuietScene.events -- The changes to the world a held run draws one of
local LEFT_OUT: number = 8 -- One ask in this many is left out of its run
local HOLDS: number = 3 -- One run in this many is held, with a change made inside its hold
local ALONE: number = 12 -- One run in this many has only the captain ask, and only about its mate
local BITS: number = 8 -- A byte's, each one slot's answer in a viewer's row
local SLICE: number = 60 -- Seconds a full slice may take, so neither side's tests run out on a loaded machine
local LYING_SHARE: number = SLICE -- The whole slice, so each slice tests its sleepers first in one order
local DELAYS: { number } = { 0.05, 0.1, 0.2 } -- Seconds from one slice to the next, the last past the fail-open time
local SLICINGS: number = 5 -- A step runs no slice for 0 of these, a starved one for 1 and a full one for the rest
local LEAVE_AT: number = STEPS // 3 -- A step whose hold a viewer leaves inside, whatever the seed gives
local RELEASE_AT: number = STEPS // 2 -- The step whose hold releases a body's slot, its pairs still kept
local GONE: string = "Distant" -- Released inside a hold, so its slot is free with its pairs still kept

-- The answers' kinds
local FREE: number = 0
local PLAYER: number = 1
local LYING: number = 2
local NPC: number = 3

-- Why an ask changes anti-ESP beyond its pair's stamp, each of which must find its quiet bit clear
local CHANGING: { string } = { "first", "stale", "life", "sleep", "wake" }

-- The reasons a pair gives once a test has run on it, so a stale ask finding one found its pair kept
local TESTED: { [string]: boolean } = { Clear = true, Hold = true, FailOpen = true, Hidden = true }

local sameRays: (rays: { any }, others: { any }) -> boolean = Twins.sameRays

type Scene = QuietScene.Scene
type Seen = QuietScene.Seen
type Side = Twins.Side

--[[
    The answers' four buffers as one string, to tell whether two takes gave
    the same
--]]

local function bytesOf(answers: any): string
	local kinds: string = buffer.tostring(answers.kinds)
	local teams: string = buffer.tostring(answers.teams)
	local visible: string = buffer.tostring(answers.visible)
	local quiet: string = buffer.tostring(answers.quiet)

	return `{kinds}{teams}{visible}{quiet}`
end

return function (): (boolean, string | nil)
	local Constants: any = Environment.load(CONSTANTS)
	local rowBytes: number = Constants.SLOTS // BITS
	local free: number = Constants.SLOTS - 1 -- A slot no body takes

	-- Two sides over the same seeded world and slices, one asking everything and one marking its quiet asks
	local scene: Scene = QuietScene.new(free, LYING_SHARE)
	local roll: (count: number) -> number = scene.roll
	local plain: Side = scene.plain
	local marked: Side = scene.marked
	local both: (change: (built: Side) -> ()) -> () = scene.both
	local asked: { number } = scene.asked
	local movable: { number } = scene.movable
	local captain: number = scene.captain
	local mateOnly: { number } = scene.mateOnly
	local nothing: { number } = scene.nothing
	local lastAsks: { { [number]: Seen } } = scene.lastAsks
	local lives: { [number]: number } = scene.lives
	local pending: { () -> () } = scene.pending
	local leave: (index: number) -> () = scene.leave
	local happen: (event: number, slot: number) -> () = scene.happen

	-- The round the plain side's asks are in, and whether a slice ran since one last opened
	local round: number = 0
	local sliced: boolean = true

	local reached: { [string]: number } = {
		first = 0,
		stale = 0,
		life = 0,
		sleep = 0,
		wake = 0,
		failOpen = 0,
		staleKept = 0,
	}
	local markCount: number = 0
	local teammates: number = 0
	local alones: number = 0
	local releasesHeld: number = 0
	local starved: number = 0
	local problem: string? = nil -- The first ask whose quiet bit disagreed with why it changes anti-ESP

	--[[
	    Every answer, reason and count the same on both sides, or what
	    differed
	--]]

	local function differs(): string?
		if bytesOf(plain.AntiEsp.answers(plain.viewers)) ~= bytesOf(marked.AntiEsp.answers(marked.viewers)) then
			return "the answers differed"
		end

		for index: number, viewer: any in plain.viewers do
			for _, target: number in asked do
				local reason: string = plain.AntiEsp.reason(viewer.key, target)
				local other: string = marked.AntiEsp.reason(marked.viewers[index].key, target)
				if reason ~= other then
					return `{viewer.key.Name}'s pair with slot {target} was {reason} against the marked side's {other}`
				end
			end
		end

		local tests: number, hiddenResults: number, failOpens: number = plain.AntiEsp.counts()
		local markedTests: number, markedHidden: number, markedFailOpens: number = marked.AntiEsp.counts()
		local lying: number, waiting: number = plain.AntiEsp.lying()
		local markedLying: number, markedWaiting: number = marked.AntiEsp.lying()

		if tests ~= markedTests or hiddenResults ~= markedHidden or failOpens ~= markedFailOpens then
			return `the counts were {tests}, {hiddenResults}, {failOpens} against {markedTests}, {markedHidden}, {markedFailOpens}`
		elseif lying ~= markedLying or waiting ~= markedWaiting then
			return `the lying counts were {lying} and {waiting} against {markedLying} and {markedWaiting}`
		end

		return nil
	end

	local marks: { number } = {} -- Reused by every turn, so entries past a turn's count are an earlier turn's

	--[[
	    One run: the marked side's answers taken at its start, a change
	    inside it when it holds, then each viewer's turn, the plain side
	    asking everything and the marked side asking only what isn't quiet,
	    in the walk's order, and taking the rest through asked
	--]]

	local function run(step: number): string?
		local alone: boolean = roll(ALONE) == 0
		local held: boolean = step == LEAVE_AT or step == RELEASE_AT or roll(HOLDS) == 0

		if held then
			both(function (built: Side)
				built.AntiEsp.hold()
			end)
			scene.holding = true
		end

		local answers: any = marked.AntiEsp.answers(marked.viewers)

		if step == RELEASE_AT then
			local gone: number = plain.slots[GONE]
			table.remove(movable, table.find(movable, gone))
			releasesHeld += 1

			both(function (built: Side)
				built.Slots.release(gone)
				built.harness.states[gone] = nil
			end)
		elseif step == LEAVE_AT then
			leave(roll(#plain.viewers) + 1)
		elseif held then
			happen(roll(EVENTS), movable[roll(#movable) + 1])
		end

		if alone and sliced then
			alones += 1
		end

		for index: number, viewer: any in plain.viewers do
			local other: any = marked.viewers[index]
			local own: number? = viewer.slot
			local count: number = 0

			local targets: { number } = asked
			if own == captain then
				targets = mateOnly
			elseif alone then
				targets = nothing
			end

			for _, target: number in targets do
				if target == own then
					continue
				elseif roll(LEFT_OUT) == 0 then
					continue
				end

				local kind: number = buffer.readu8(answers.kinds, target)
				local teammate: boolean = kind == PLAYER
					and own ~= nil
					and buffer.readf64(answers.teams, own * 8) == buffer.readf64(answers.teams, target * 8)
				local byte: number = (index - 1) * rowBytes + target // BITS
				local bit: number = bit32.lshift(1, target % BITS)
				local quiet: boolean = bit32.btest(buffer.readu8(answers.quiet, byte), bit)
				local shown: boolean = kind == FREE
					or kind == NPC
					or teammate
					or bit32.btest(buffer.readu8(answers.visible, byte), bit)

				-- Why the ask changes more than its pair's stamp, from what the plain side's last ask left the pair with
				local why: string = "read"
				if teammate then
					why = "teammate"
					teammates += 1
				elseif kind == PLAYER or kind == LYING then
					if sliced then
						round += 1
						sliced = false
					end

					local lying: boolean = kind == LYING
					local last: Seen? = lastAsks[index][target]
					if last == nil then
						why = "first"
					elseif last.round < round - 1 then
						why = "stale"
					elseif last.life ~= lives[target] then
						why = "life"
					elseif last.lying ~= lying then
						why = lying and "sleep" or "wake"
					else
						why = "kept"
					end

					lastAsks[index][target] = { round = round, life = lives[target], lying = lying }
				end

				local before: string = plain.AntiEsp.reason(viewer.key, target)
				local hidden: boolean = plain.AntiEsp.isHidden(viewer, target)
				if hidden == shown then
					return `{viewer.key.Name}'s ask about slot {target} gave hidden {hidden} against its answer`
				end

				-- A teammate's ask goes as an ask whatever its bit, as the relay sends it
				local failedOpen: boolean = false
				if quiet and not teammate then
					count += 1
					marks[count] = target
					markCount += 1
				else
					local _, _, opened: number = marked.AntiEsp.counts()
					marked.AntiEsp.isHidden(other, target)
					local _, _, failOpens: number = marked.AntiEsp.counts()
					failedOpen = failOpens > opened
				end

				if why == "kept" then
					if failedOpen then
						reached.failOpen += 1
					elseif not quiet and problem == nil then
						problem = `{viewer.key.Name}'s ask about slot {target} only stamped its pair, yet wasn't quiet`
					end
				elseif table.find(CHANGING, why) then
					if quiet and problem == nil then
						problem = `{viewer.key.Name}'s {why} ask about slot {target} was quiet`
					elseif not quiet then
						reached[why] += 1

						if why == "stale" and TESTED[before] then
							reached.staleKept += 1
						end
					end
				end
			end

			marked.AntiEsp.asked(other, marks, count)
		end

		if held then
			both(function (built: Side)
				built.AntiEsp.release()
			end)
			scene.holding = false

			for _, update: () -> () in pending do
				update()
			end
			table.clear(pending)
		end

		return nil
	end

	local now: number = 0

	for step: number = 1, STEPS do
		-- The world changes between runs, the same on both sides
		scene.change()

		-- No slice, so two runs share a round; a starved slice that tests nothing; or one with time for every test
		local slicing: number = roll(SLICINGS)
		if slicing ~= 0 then
			now += DELAYS[roll(#DELAYS) + 1]
			local budget: number = SLICE
			if slicing == 1 then
				budget = 0
				starved += 1
			end

			both(function (built: Side)
				built.harness:slice(now, budget)
			end)
			sliced = true

			if not sameRays(plain.harness.rays, marked.harness.rays) then
				return false, `Step {step}'s slice cast other rays on the marked side`
			end
		end

		local failed: string? = run(step)
		if failed then
			return false, `Step {step}: {failed}`
		end

		local differed: string? = differs()
		if differed then
			return false, `After step {step}, {differed}`
		elseif problem then
			return false, `Step {step}: {problem}`
		end
	end

	local leavesHeld: number = scene.leavesHeld

	-- The seed reached every ask that changes anti-ESP with its quiet bit clear, and marked the rest
	for _, why: string in CHANGING do
		if reached[why] == 0 then
			return false, `No {why} ask was reached`
		end
	end

	if reached.failOpen == 0 or reached.staleKept == 0 then
		return false, `The seed gave {reached.failOpen} fail-opens and {reached.staleKept} stale asks of a kept pair`
	elseif markCount == 0 or teammates == 0 or alones == 0 then
		return false,
			`The seed gave {markCount} marks, {teammates} teammate asks and {alones} runs of the captain alone`
	elseif leavesHeld == 0 or releasesHeld == 0 or starved == 0 then
		return false,
			`The seed gave {leavesHeld} held leaves, {releasesHeld} held releases and {starved} starved slices`
	end

	return true, nil
end
