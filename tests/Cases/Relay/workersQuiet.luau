--[[
    The real anti-ESP under three relays, serial, on workers marking quiet
    asks and on workers with every quiet row emptied: each step, through
    every path a round takes, the marking side ends as the last
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local AntiEspSides = require("../../Fixtures/Relay/AntiEspSides")
local AntiEspSteps = require("../../Fixtures/Relay/AntiEspSteps")

local WORKERS: number = 2
local FAILING: number = 2 -- The worker whose run the planted failure throws in
local INVALID_SLOT: number = AntiEspSides.slots -- A slot the slot table never has, whose viewer's turn throws
local SEED: number = 20261118
local CENTER: vector = vector.create(600, 0, -900)
local SPREAD: number = 150
local PLAYERS: number = 10
local MODERATOR_AT: vector = vector.create(3600, 0, 2600)
local THROW_AT: number = 4 -- The thrower's place in the list, with viewers of both workers after it

-- The steps each path is taken in, as their names say. Up to MIXED every path keeps serial's order, so the emptied
-- side must match serial there, and from MIXED on a path may leave the workers apart from serial
local STEPS: number = 34
local WATCH_FROM: number = 3
local TEAM_STEP: number = 5 -- A player with pairs joins a team inside the window, so its pairs turn teammates'
local WINDOW_STEP: number = 7 -- A move and the relay's calls inside the window
local LEAVE_STEP: number = 9 -- A viewer leaves inside the window, and is handed in again the step after
local LATE_STEP: number = 11 -- A viewer's first run, on a worker
local WATCH_UNTIL: number = 12
local UNTEAM_STEP: number = 14
local WALLED_FROM: number = 6 -- Every ray blocked these steps, past the hold, so pairs turn hidden and get withheld
local WALLED_UNTIL: number = 15
local MIXED_STEP: number = 18 -- A view made in process, so every run from here is mixed
local THROW_STEP: number = 21 -- A turn that throws, its viewer gone the step after
local FAIL_STEP: number = 24 -- A worker's run throws
local DROP_STEP: number = 27 -- The round lands and is given up anyway
local LATE_DROP_STEP: number = 30 -- The round is given up and lands with the next

-- The steps above that the fixture's window and rounds take their paths in
local PLAN: AntiEspSteps.Plan = {
	team = TEAM_STEP,
	unteam = UNTEAM_STEP,
	window = WINDOW_STEP,
	leave = LEAVE_STEP,
	mixed = MIXED_STEP,
	fail = FAIL_STEP,
	drop = DROP_STEP,
	lateDrop = LATE_DROP_STEP,
}

local withMarks: (reference: { string }, marking: { string }) -> { string } = AntiEspSteps.withMarks
local bytesOf: (answers: any) -> string = AntiEspSteps.bytesOf

type Scene = AntiEspSides.Scene
type Side = AntiEspSides.Side

--[[
    The first line two lists differ at, named as what they list, or nil
--]]

local function compare(what: string, first: { string }, second: { string }): string?
	for index: number = 1, math.max(#first, #second) do
		if first[index] ~= second[index] then
			local expected: string = string.sub(first[index] or "nothing", 1, 60)
			local got: string = string.sub(second[index] or "nothing", 1, 60)

			return `{what} {index} was "{expected}" against "{got}"`
		end
	end

	return nil
end

--[[
    The first way two sides' step differs, the second side's log read as
    the first's with the second's marks put back, or nil: sends, asks and
    marks, frames, what threw, rays, anti-ESP's export, reasons and counts,
    and the relay's counts, keyframes and sends by key
--]]

local function differs(first: Side, second: Side, scene: Scene, top: number): string?
	local names: { [any]: string } = scene.names
	local why: string? = compare("send, ask or mark", withMarks(first.log, second.log), second.log)
		or compare("frame", first.frames, second.frames)
	if why then
		return why
	elseif first.failure ~= second.failure then
		return `the step ended "{first.failure}" against "{second.failure}"`
	elseif #first.rays ~= #second.rays then
		return `{#first.rays // 2} rays were cast against {#second.rays // 2}`
	end

	for index: number, ray: vector in first.rays do
		if second.rays[index] ~= ray then
			return `ray {(index + 1) // 2} differed`
		end
	end

	if bytesOf(first.AntiEsp.answers(first.viewers)) ~= bytesOf(second.AntiEsp.answers(second.viewers)) then
		return "anti-ESP's export differed"
	end

	local tests: number, hidden: number, failOpens: number = first.AntiEsp.counts()
	local otherTests: number, otherHidden: number, otherFailOpens: number = second.AntiEsp.counts()
	if tests ~= otherTests or hidden ~= otherHidden or failOpens ~= otherFailOpens then
		return `anti-ESP's counts were {tests}, {hidden}, {failOpens} against {otherTests}, {otherHidden}, {otherFailOpens}`
	elseif first.lyingTests ~= second.lyingTests or first.lyingWaiting ~= second.lyingWaiting then
		local lying: string = `{first.lyingTests}, {first.lyingWaiting}`

		return `the lying counts were {lying} against {second.lyingTests}, {second.lyingWaiting}`
	end

	local sent: number, cut: number, visited: number = first.Relay.counts()
	local otherSent: number, otherCut: number, otherVisited: number = second.Relay.counts()
	if sent ~= otherSent or cut ~= otherCut or visited ~= otherVisited then
		return `the relay's counts were {sent}, {cut}, {visited} against {otherSent}, {otherCut}, {otherVisited}`
	end

	for _, key: any in scene.everyone do
		if buffer.tostring(first.Relay.keyframe(key)) ~= buffer.tostring(second.Relay.keyframe(key)) then
			return `{names[key]}'s keyframe differed`
		end

		for slot: number = 0, top do
			if first.AntiEsp.reason(key, slot) ~= second.AntiEsp.reason(key, slot) then
				return `{names[key]}'s reason for slot {slot} differed`
			elseif first.Relay.isSent(key, slot) ~= second.Relay.isSent(key, slot) then
				return `{names[key]}'s isSent for slot {slot} differed`
			end
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	-- The three relays' shared scene, through each path a round takes
	local scene: Scene = AntiEspSides.new(SEED)
	local random: () -> number = scene.random
	local names: { [any]: string } = scene.names

	-- What the marking side reached: its marks, and its asks whose quiet bit was set, each a teammate's
	local reached: { [string]: number } = { marks = 0, quietTeammates = 0, leaverMarks = 0 }
	local problem: string? = nil

	--[[
	    Checks an ask once its side logs it: an ask the marking side's workers
	    sent as an ask though its quiet bit was set must be a teammate's
	--]]

	local function ask(built: Side, viewer: any, slot: number)
		local quiet: buffer? = built.quiet
		local row: number? = built.rows[viewer.key]
		if quiet and row ~= nil then
			local at: number = row + slot // 8
			if bit32.btest(buffer.readu8(quiet, at), bit32.lshift(1, slot % 8)) then
				if built.AntiEsp.reason(viewer.key, slot) == "Teammate" then
					reached.quietTeammates += 1
				elseif problem == nil then
					problem = `{names[viewer.key]}'s quiet ask about slot {slot} came back as an ask`
				end
			end
		end
	end

	--[[
	    A relay and anti-ESP started on the example's tables: serially, or
	    on workers in a stand-in pool whose failing worker is handed an own
	    hand-in too short to read while the scene corrupts, either marking
	    quiet asks or with every quiet row emptied
	--]]

	local function side(name: string, workers: number?, emptied: boolean?): Side
		--[[
		    Refuses a mark handed to a side that marks nothing
		--]]

		local function mark()
			if emptied or not workers then
				error(`The {name} side was handed a mark`)
			end
		end

		return scene.add(name, workers, { failing = FAILING, emptied = emptied, ask = ask, mark = mark })
	end

	local serial: Side = side("serial", nil, nil)
	local marking: Side = side("marking", WORKERS, false)
	local emptied: Side = side("emptied", WORKERS, true)
	local sides: { Side } = scene.sides
	local onWorkers: { Side } = { marking, emptied }

	--[[
	    A body of a kind resting on the ground on every side, in the same slot
	--]]

	local function spawn(kind: string, at: vector): number
		local slot: number = serial.Slots.take(kind)
		local facing: number = random() * 2 * math.pi

		for _, built: Side in sides do
			if built ~= serial and built.Slots.take(kind) ~= slot then
				error("The slot tables gave a body different slots")
			end

			built.Slots.setEntry(slot, { kind = kind, rig = "A" })

			local state: any = built.State.new()
			state.position = at
			state.facing = facing
			state.mode = "Ground"
			state.grounded = true
			state.groundMaterial = roblox.Enum.Material.Grass
			built.states[slot] = state
		end

		return slot
	end

	for index: number = 1, PLAYERS do
		local at: vector = CENTER + vector.create((random() - 0.5) * SPREAD, 0, (random() - 0.5) * SPREAD)
		AntiEspSteps.join(scene, `Player{index}`, at, spawn("Player", at))
	end

	AntiEspSteps.join(scene, "Moderator", MODERATOR_AT)
	spawn("Npc", CENTER + vector.create(15, 0, 0))
	spawn("Sleeper", CENTER + vector.create(-20, 0, 10))
	spawn("Body", CENTER + vector.create(0, 0, -25))
	AntiEspSteps.tap(scene)

	local top: number = 0
	local paths: { [string]: boolean } = {}

	for step: number = 1, STEPS do
		-- The viewers each path adds or takes out before the run, alike on every side
		if step == LEAVE_STEP + 1 then
			for _, built: Side in sides do
				local viewer: any = built.byName.Player7
				built.clients[viewer.key] = { newest = 0, received = {} }
				viewer.acknowledged = 0
				viewer.received = 0
				table.insert(built.viewers, viewer)
			end
		elseif step == LATE_STEP then
			local at: vector = CENTER + vector.create(30, 0, 30)
			AntiEspSteps.join(scene, "Late", at, spawn("Player", at))
		elseif step == MIXED_STEP then
			for _, built: Side in onWorkers do
				built.Relay.useWorkers(false)
			end

			local at: vector = CENTER + vector.create(-30, 0, -30)
			AntiEspSteps.join(scene, "Local", at, spawn("Player", at))
		elseif step == THROW_STEP then
			AntiEspSteps.join(scene, "Thrower", CENTER, nil, THROW_AT)
			for _, built: Side in sides do
				built.byName.Thrower.slot = INVALID_SLOT
			end
		elseif step == THROW_STEP + 1 then
			for _, built: Side in sides do
				local viewer: any = built.byName.Thrower
				table.remove(built.viewers, table.find(built.viewers, viewer))
				built.Relay.remove(viewer.key)
			end
		end

		if step == WATCH_FROM or step == WATCH_UNTIL then
			for _, built: Side in sides do
				built.byName.Moderator.target = step == WATCH_FROM and built.byName.Player2.key or nil
			end
		end

		-- Every player moves alike on every side, its viewer standing where it does
		top = math.max(top, AntiEspSteps.walk(scene))

		-- Walls and a slice, alike on every side, or none so two runs share a round
		AntiEspSteps.slice(scene, step, WALLED_FROM, WALLED_UNTIL)

		-- The serial run, then each worker side's through its window and the path the step takes
		AntiEspSteps.round(scene, serial, onWorkers, step, PLAN)

		-- The marking side against the emptied one on everything, and against serial wherever the emptied side matches
		local why: string? = differs(emptied, marking, scene, top)
		if why ~= nil then
			return false, `Step {step}: the marking side against the emptied one: {why}`
		elseif problem ~= nil then
			return false, `Step {step}: {problem}`
		end

		local apart: string? = differs(serial, emptied, scene, top)
		if apart == nil then
			why = differs(serial, marking, scene, top)
			if why ~= nil then
				return false, `Step {step}: the marking side against serial: {why}`
			end
		elseif step < MIXED_STEP then
			return false, `Step {step}: the emptied side against serial, before any path that may part them: {apart}`
		end

		-- What each path reached on the marking side
		for _, line: string in marking.log do
			if string.sub(line, 1, 4) == "mark" then
				reached.marks += 1
				if step == LEAVE_STEP and string.find(line, "Player7", 1, true) then
					reached.leaverMarks += 1
				end
			end
		end

		if step == THROW_STEP and string.find(marking.failure, "not 4096", 1, true) then
			paths.thrown = true
		elseif step == FAIL_STEP and string.find(marking.failure, "out of bounds", 1, true) then
			paths.failed = true
		elseif step == DROP_STEP or step == LATE_DROP_STEP then
			-- A round given up hands in nothing, though its in-process turns ask at its dispatch
			for _, line: string in marking.log do
				if string.sub(line, 1, 4) == "mark" then
					return false, `Step {step}: the round given up handed anti-ESP a mark`
				end
			end

			paths[`dropped {step}`] = true
		end

		-- Each client's acknowledgment of everything it read, which every side takes in the next run
		AntiEspSteps.acknowledge(scene)
	end

	-- Every path was taken, and the marks were used through them
	for _, path: string in { "thrown", "failed", `dropped {DROP_STEP}`, `dropped {LATE_DROP_STEP}` } do
		if not paths[path] then
			return false, `The {path} path wasn't reached as planned`
		end
	end

	for name: string, count: number in reached do
		if count == 0 then
			return false, `The marking side reached no {name}`
		end
	end

	local tests: number, _, failOpens: number = marking.AntiEsp.counts()
	local homes: number, views: { number } = marking.Relay.homes()
	if tests == 0 or failOpens == 0 then
		return false, `The slices ran {tests} tests and {failOpens} fail-opens`
	elseif homes == 0 or views[1] == 0 or views[2] == 0 then
		return false, `The marking side held {homes} views in process and {views[1]} and {views[2]} on its workers`
	end

	return true, nil
end
