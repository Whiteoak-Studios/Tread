--[[
    The server's NPCs: bodies with no owning client, each in a slot of its
    own, stepped from the server's last command in a tick stage of their
    own, in slot order, or round from a cursor under a time budget
--]]

--!strict
--!native
local Npc = {}
Npc.__index = Npc

local Collide = require(script.Parent.Parent.Step.Collide)
local Constants = require(script.Parent.Parent.Constants)
local Hulls = require(script.Parent.Parent.Step.Hulls)
local Math = require(script.Parent.Parent.Step.Math)
local Orders = require(script.Orders)
local Range = require(script.Parent.Range)
local Reports = require(script.Parent.Reports)
local Roster = require(script.Roster)
local Slots = require(script.Parent.Slots)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)
local Types = require(script.Parent.Config.Types.Npc)

local PLAY_BOUND: number = Constants.PLAY_BOUND
local LAST_TICK: number = 2 ^ 16 - 1 -- The top of the u16 a tick and a command number ride in, wrapped by the tick loop

type Command = State.Command
type Fields = Types.Fields
type Landed = Types.Landed
type Npc = Types.Npc
type State = State.State
type World = State.World

local Bodies: { Npc } = Store.bodies
local Active: World? = nil -- The server's world the NPCs step in, once Npcs.start has run
local Budget: number? = nil -- Seconds a tick's walk may take before an NPC waits, nil while the cap is off

local Npcs = {}

--[[
    Starts the NPCs on the server's world, the one World.new built for the
    players, the callback each landing that counted is handed to, and the
    clock in seconds a budget is timed on, os.clock by default, so a case
    can set the time by hand. It runs once, before the first NPC is made
--]]

function Npcs.start(world: World, landed: Landed, clock: (() -> number)?)
	if Active then
		error("Npcs.start runs once, and it has already run", 2)
	elseif type(world) ~= "table" then
		error(`Npcs.start takes the server's World, not a {typeof(world)}`, 2)
	elseif type(landed) ~= "function" then
		error(`Npcs.start takes the landing callback as a function, not a {typeof(landed)}`, 2)
	elseif clock ~= nil and type(clock) ~= "function" then
		error(`Npcs.start takes the clock as a function giving seconds, not a {typeof(clock)}`, 2)
	end

	Active = world
	Store.onLanded = landed
	Store.clock = clock or os.clock
end

--[[
    Sets the seconds of the clock a tick's walk of the NPCs may take before
    the rest wait a tick, or turns the cap off with nil, so the walk reads
    no clock and every awake NPC steps every tick. Turned off, it drops every
    exact check a wait left owed, which a walk with no cap never runs
--]]

function Npcs.setBudget(seconds: number?)
	if seconds ~= nil and (type(seconds) ~= "number" or not Math.finite(seconds) or seconds < 0) then
		error(`Npcs.setBudget takes nil or a finite number of seconds of 0 or more, not {seconds}`, 2)
	end

	Budget = seconds

	if seconds == nil then
		for _, npc: Npc in Bodies do
			npc._owesExact = false
		end
	end
end

--[[
    The seconds a tick's walk of the NPCs may take before the rest wait, or
    nil while the cap is off
--]]

function Npcs.budget(): number?
	return Budget
end

--[[
    How many NPC steps a budget has made wait since start, a running count
    the server's stats read as its change since the last read
--]]

function Npcs.waited(): number
	return Store.waited
end

-- A command with no input, looking along facing, its presses all off
local function newCommand(facing: number): Command
	return {
		number = 0,
		forward = 0,
		right = 0,
		jump = false,
		crouch = false,
		sprint = false,
		aim = false,
		pressed = { jump = false, crouch = false, sprint = false, aim = false },
		yaw = facing,
		pitch = 0,
		lean = 0,
		headYaw = 0,
		headPitch = 0,
		fields = {},
	}
end

-- Puts an NPC in the stepping order, before the first whose slot is higher
local function insert(npc: Npc)
	local index: number = #Bodies + 1

	for at: number, other: Npc in Bodies do
		if other.slot > npc.slot then
			index = at
			break
		end
	end

	table.insert(Bodies, index, npc)
end

--[[
    Makes an NPC in a slot of its own, its feet at position and facing
    along facing, awake on a command with no input. Its exact depenetration
    runs as at any spawn, a body no spot frees is reported stuck, and the
    range query holds it where it ends
--]]

function Npcs.create(position: vector, facing: number): Npc
	local world: World? = Active
	if not world then
		error("Npcs.create ran before Npcs.start handed it the server's world", 2)
	elseif type(position) ~= "vector" then
		error(`Npcs.create takes its position as a vector, not a {typeof(position)}`, 2)
	elseif
		not (math.abs(position.x) <= PLAY_BOUND and math.abs(position.z) <= PLAY_BOUND and Math.finite(position.y))
	then
		error(`Npcs.create takes a finite position inside the {PLAY_BOUND}-stud play bound, not {position}`, 2)
	elseif type(facing) ~= "number" or not Math.finite(facing) then
		error(`Npcs.create takes a finite facing in radians, not {facing}`, 2)
	end

	local state: State = State.new()
	state.position = position
	state.facing = facing
	state.apex = position.y
	state.groundHeight = position.y
	state.eyeHeight = Math.quantizeEye(world.settings.eyeStanding)
	state.npc = true

	-- Before the slot is taken, so a game collision function that throws here holds no slot
	Hulls.refresh(world)
	local stuck: number? = Collide.depenetrate(state, world, true)

	local slot: number?, generation: number? = Slots.take("Npc")
	if slot == nil or generation == nil then
		error("Npcs.create found no slot free for an NPC", 2)
	end

	local fields: Fields = {
		slot = slot,
		generation = generation,
		_state = state,
		_command = newCommand(facing),
		_awake = true,
		_live = true,
		_waited = false,
		_owesExact = false,
	}
	local npc: Npc = setmetatable(fields, Npc) :: any

	Range.set(slot, state.position)
	insert(npc)

	if stuck then
		Reports.fire(nil, "stuck", stuck)
	end

	return npc
end

--[[
    The npcs stage of one tick, which runs after every player has stepped:
    each awake NPC in slot order, each under its own xpcall, so one whose
    game rules throw is left unstepped and the rest still step. With a
    budget set, the walk rotates and the NPCs left wait a tick
--]]

function Npcs.step(tick: number)
	local world: World? = Active
	if not world then
		error("Npcs.step ran before Npcs.start handed it the server's world", 2)
	elseif type(tick) ~= "number" or tick % 1 ~= 0 or tick < 0 or tick > LAST_TICK then
		error(`Npcs.step takes the tick as a whole number of 0 or more, at most {LAST_TICK}, not {tick}`, 2)
	end

	world.tick = tick
	Hulls.refresh(world)

	-- A copy, so a callback that makes an NPC mid-stage waits for the next tick and one it destroys is skipped
	local bodies: { Npc } = table.clone(Bodies)
	local budget: number? = Budget
	Roster.step(bodies, world, tick, budget)
end

--[[
    Visits every live NPC, awake or idle, in slot order. A copy is walked,
    so a visit may make or destroy one
--]]

function Npcs.each(visit: (npc: Npc) -> ())
	if type(visit) ~= "function" then
		error(`Npcs.each takes a function, not a {typeof(visit)}`, 2)
	end

	for _, npc: Npc in table.clone(Bodies) do
		if npc._live then
			visit(npc)
		end
	end
end

local _: Types.Orders = Orders
local _: typeof(Orders) = {} :: Types.Orders

-- Each of the NPC's methods is defined in Orders, and a name defined twice is a bug
local parts: { any } = { Orders }

for _, part in parts do
	for name: string, method in part do
		assert(Npc[name] == nil, `Npc.{name} is defined twice`)
		Npc[name] = method
	end
end

return Npcs
