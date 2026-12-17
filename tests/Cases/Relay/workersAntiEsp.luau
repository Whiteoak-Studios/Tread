--[[
    The real anti-ESP over seeded slices and walls, serially and on two
    stand-in workers that send its quiet asks back as marks: the same sends,
    asks, rays, export, tap frames, reasons and counts, and the same stop
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local AntiEspSides = require("../../Fixtures/Relay/AntiEspSides")
local AntiEspSteps = require("../../Fixtures/Relay/AntiEspSteps")

local WORKERS: number = 2
local INVALID_SLOT: number = AntiEspSides.slots -- A slot the slot table never has, whose viewer's turn throws
local SEED: number = 20261117
local CENTER: vector = vector.create(-100, 0, 1200)
local SPREAD: number = 160
local PLAYERS: number = 12
local STEPS: number = 36
local MODERATOR_AT: vector = vector.create(3000, 0, -3000)
local WATCH_FROM: number = 6
local WATCH_UNTIL: number = 26
local THROW_AT: number = 5 -- The thrower's place in the last step's list, with viewers of both workers after it
local WALLED_FROM: number = 8 -- Every ray blocked these steps, past the hold, so pairs turn hidden and get withheld
local WALLED_UNTIL: number = 22

local withMarks: (reference: { string }, marking: { string }) -> { string } = AntiEspSteps.withMarks
local bytesOf: (answers: any) -> string = AntiEspSteps.bytesOf

type Scene = AntiEspSides.Scene
type Side = AntiEspSides.Side

--[[
    The first line the serial side's list and the workers' differ at, named
    as what they list, or nil
--]]

local function compare(what: string, serial: { string }, workers: { string }): string?
	for index: number = 1, math.max(#serial, #workers) do
		if serial[index] ~= workers[index] then
			local expected: string = string.sub(serial[index] or "nothing", 1, 60)
			local got: string = string.sub(workers[index] or "nothing", 1, 60)

			return `{what} {index} was "{expected}" serially and "{got}" on the workers`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	-- A relay and anti-ESP started on the example's tables, serially and with that many workers in a stand-in pool
	local scene: Scene = AntiEspSides.new(SEED)
	local random: () -> number = scene.random
	local names: { [any]: string } = scene.names
	local serial: Side = scene.add("serial", nil)
	local workers: Side = scene.add("workers", WORKERS)
	local sides: { Side } = scene.sides

	--[[
	    A body of a kind resting on the ground on both sides, in the same slot
	--]]

	local function spawn(kind: string, at: vector): number
		local slot: number = serial.Slots.take(kind)
		if workers.Slots.take(kind) ~= slot then
			error("The two slot tables gave a body different slots")
		end

		local facing: number = random() * 2 * math.pi
		for _, built: Side in sides do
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

	local top: number = serial.byName[`Player{PLAYERS}`].slot + 3
	local reached: { [string]: number } = { asks = 0, hidden = 0, withheld = 0, frames = 0, marks = 0, rays = 0 }

	for step: number = 1, STEPS + 1 do
		local throwing: boolean = step > STEPS
		if throwing then
			AntiEspSteps.join(scene, "Thrower", CENTER, nil, THROW_AT)
			for _, built: Side in sides do
				built.byName.Thrower.slot = INVALID_SLOT
			end
		elseif step == WATCH_FROM then
			for _, built: Side in sides do
				built.byName.Moderator.target = built.byName.Player2.key
			end
		elseif step == WATCH_UNTIL then
			for _, built: Side in sides do
				built.byName.Moderator.target = nil
			end
		end

		-- Every player moves alike on both sides, its viewer standing where it does
		AntiEspSteps.walk(scene)

		-- Walls and a slice, alike on both sides, or none so two runs share a round
		AntiEspSteps.slice(scene, step, WALLED_FROM, WALLED_UNTIL)

		local serialRan: boolean, serialError: any = pcall(serial.Relay.run, step, serial.viewers, serial.states, {})

		local workersRan: boolean, workersError: any =
			pcall(workers.Relay.run, step, workers.viewers, workers.states, {})
		if workersRan then
			workers.AntiEsp.hold()
			workers.pool:deliver()
			workersRan, workersError = pcall(workers.Relay.finish)
			workers.AntiEsp.release()
		end

		for _, built: Side in sides do
			if built.Taps.observing then
				built.Taps.finish(step)
			end
		end

		local why: string? = compare(`Step {step}'s send, ask or mark`, withMarks(serial.log, workers.log), workers.log)
			or compare(`Step {step}'s frame`, serial.frames, workers.frames)
		if why ~= nil then
			return false, why
		elseif serialRan ~= workersRan or (not serialRan and `{serialError}` ~= `{workersError}`) then
			return false, `Step {step} ended "{serialError}" serially and "{workersError}" on the workers`
		elseif throwing then
			if serialRan or not string.find(`{serialError}`, "not 4096", 1, true) then
				return false, `The thrower's step ended "{serialError}" serially`
			end

			break
		elseif not serialRan then
			return false, `Step {step} threw: {serialError}`
		end

		local tests: number, hidden: number, failOpens: number = serial.AntiEsp.counts()
		local workerTests: number, workerHidden: number, workerFailOpens: number = workers.AntiEsp.counts()
		if tests ~= workerTests or hidden ~= workerHidden or failOpens ~= workerFailOpens then
			return false,
				`Step {step}'s counts were {tests}, {hidden}, {failOpens} serially and {workerTests}, {workerHidden}, {workerFailOpens} on the workers`
		end

		local lying: number, waiting: number = serial.AntiEsp.lying()
		local workerLying: number, workerWaiting: number = workers.AntiEsp.lying()
		if lying ~= workerLying or waiting ~= workerWaiting then
			return false,
				`Step {step}'s lying counts were {lying}, {waiting} serially and {workerLying}, {workerWaiting} on the workers`
		elseif #serial.rays ~= #workers.rays then
			return false, `Step {step} cast {#serial.rays // 2} rays serially and {#workers.rays // 2} on the workers`
		end

		for index: number, ray: vector in serial.rays do
			if workers.rays[index] ~= ray then
				return false, `Step {step}'s ray {(index + 1) // 2} differed on the workers`
			end
		end

		if bytesOf(serial.AntiEsp.answers(serial.viewers)) ~= bytesOf(workers.AntiEsp.answers(workers.viewers)) then
			return false, `Step {step} left anti-ESP's export otherwise on the workers`
		end

		for index: number, viewer: any in serial.viewers do
			for slot: number = 0, top do
				local reason: string = serial.AntiEsp.reason(viewer.key, slot)
				if reason ~= workers.AntiEsp.reason(workers.viewers[index].key, slot) then
					return false, `Step {step}: {names[viewer.key]}'s reason for slot {slot} differs`
				end
			end
		end

		for _, line: string in serial.log do
			if string.sub(line, 1, 3) == "ask" then
				reached.asks += 1
				if string.sub(line, -4) == "true" then
					reached.hidden += 1
				end
			elseif string.sub(line, 1, 8) == "withheld" then
				reached.withheld += 1
			end
		end

		reached.frames += #serial.frames
		reached.rays += #serial.rays // 2
		for _, line: string in workers.log do
			if string.sub(line, 1, 4) == "mark" then
				reached.marks += 1
			end
		end

		-- Each client's acknowledgment of everything it read, which both sides take in the next run
		AntiEspSteps.acknowledge(scene)
	end

	for name: string, count: number in reached do
		if count == 0 then
			return false, `No step reached any {name}`
		end
	end

	local tests: number, _, failOpens: number = serial.AntiEsp.counts()
	if tests == 0 or failOpens == 0 then
		return false, `The slices ran {tests} tests and {failOpens} fail-opens`
	end

	return true, nil
end
