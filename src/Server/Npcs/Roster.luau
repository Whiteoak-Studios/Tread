--[[
    The npcs stage's walk of one tick: each awake NPC stepped from its
    command under its own xpcall, in slot order, or round from a cursor
    under a time budget, the NPCs left waiting a tick
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Range = require(script.Parent.Parent.Range)
local Reports = require(script.Parent.Parent.Reports)
local State = require(script.Parent.Parent.Parent.Step.State)
local Step = require(script.Parent.Parent.Parent.Step)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Npc)

local EXACT_EVERY: number = Constants.EXACT_EVERY
local STAGE: string = "npcs" -- The tick stage the NPCs step in, which a body's failed step is reported under

type Command = State.Command
type Landed = Types.Landed
type Npc = Types.Npc
type Pressed = State.Pressed
type State = State.State
type World = State.World

local Before: State = State.new() -- A body's state before its step, put back when the step throws
local Current: number = 0 -- The slot being stepped, which a failed step's warning names
local Cursor: number = 0 -- The slot a budgeted walk starts at, that of the first NPC that waited in the last

local Roster = {}

-- Runs where the step's error was raised, so its warning keeps the stack
local function warnFailure(message: unknown)
	local reason: string = debug.traceback(tostring(message), 2)
	warn(`The step of the NPC in slot {Current} threw, and it was left unstepped for the tick: {reason}`)
end

--[[
    One NPC's step from its command, numbered by the tick, under its own
    xpcall, running depenetration's exact check whatever the tick when
    exact is set. A step that throws puts the body back as it was, keeps
    its presses for the next step and is reported; one that runs clears
    them, moves the range query, and reports its stuck depth and its landing
--]]

local function advance(npc: Npc, world: World, tick: number, exact: boolean?)
	local state: State = npc._state
	local command: Command = npc._command
	command.number = tick

	State.copy(state, Before)
	Current = npc.slot

	local stepped: boolean, landed: number?, stuck: number? =
		xpcall(Step.advance, warnFailure, state, command, world, exact)
	if not stepped then
		State.copy(Before, state)
		Hulls.moved(world, state)
		Reports.fire(nil, "stage", STAGE)

		return
	end

	Hulls.moved(world, state)

	local pressed: Pressed = command.pressed
	pressed.jump = false
	pressed.crouch = false
	pressed.sprint = false
	pressed.aim = false

	Range.set(npc.slot, state.position)

	if stuck then
		Reports.fire(nil, "stuck", stuck)
	end

	local onLanded: Landed? = Store.onLanded
	if onLanded and landed and landed > 0 then
		onLanded(npc, landed)
	end
end

--[[
    A tick's walk under a budget: in slot order from the cursor, round to
    it, an NPC whose last turn in a walk was a wait steps whatever the time,
    and any other waits once the budget's seconds have passed since the walk
    began, keeping its presses. One that waits on a tick of the step's
    every-tenth exact check owes it, and its next step runs it and clears
    the debt, a step that throws included. The first to wait is where the
    next starts
--]]

local function walk(bodies: { Npc }, world: World, tick: number, budget: number)
	local count: number = #bodies
	local first: number = 1
	for index: number = 1, count do
		if bodies[index].slot >= Cursor then
			first = index
			break
		end
	end

	local began: number = Store.clock()
	local spent: boolean = false
	local cursor: number? = nil

	for offset: number = 0, count - 1 do
		local npc: Npc = bodies[(first + offset - 1) % count + 1]
		if npc._live and npc._awake then
			-- Once spent it stays spent, so the clock is read no more that walk
			if not npc._waited then
				spent = spent or Store.clock() - began >= budget
			end

			if npc._waited or not spent then
				local owed: boolean = npc._owesExact
				npc._waited = false
				npc._owesExact = false
				advance(npc, world, tick, owed)
			else
				npc._waited = true
				npc._owesExact = tick % EXACT_EVERY == 0
				Store.waited += 1
				cursor = cursor or npc.slot
			end
		end
	end

	if cursor then
		Cursor = cursor
	end
end

--[[
    Steps a tick's copy of the NPCs: each awake one in slot order, or with a
    budget set, the walk that rotates from the cursor and leaves the rest
    waiting a tick
--]]

function Roster.step(bodies: { Npc }, world: World, tick: number, budget: number?)
	if budget then
		walk(bodies, world, tick, budget)

		return
	end

	for _, npc: Npc in bodies do
		if npc._live and npc._awake then
			advance(npc, world, tick)
		end
	end
end

return Roster
