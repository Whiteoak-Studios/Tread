--[[
    The owner's prediction: a command sampled and stepped each simulation
    tick, a Move each relay tick, each OwnerState reconciled and the clock
    held at its lead, and the body and its eye drawn between ticks
--]]

--!strict
--!native
local Commands = require(script.Commands)
local Constants = require(script.Parent.Parent.Constants)
local Draw = require(script.Draw)
local Eye = require(script.Parent.Parent.Step.Eye)
local Lead = require(script.Lead)
local Mantle = require(script.Parent.Parent.Step.Mantle)
local Math = require(script.Parent.Parent.Step.Math)
local Move = require(script.Parent.Parent.Codec.Move)
local OwnerState = require(script.Parent.Parent.Codec.OwnerState)
local Public = require(script.Parent.Parent.Step.Public)
local Reconcile = require(script.Reconcile)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Step.State)
local Store = require(script.Store)

local OWNER_ACK_BYTES: number = Constants.OWNER_ACK_BYTES
local WRAP: number = Constants.U16_VALUES -- The numbers a u16 command number or wire tick holds
local NOTHING: State.Values = {} -- What nothing held copies as, never written
local UNSTARTED: string = "Predict.start must run before any other Predict call" -- Each member raises it at level 2

type Callback = Store.Callback
type Entry = Store.Entry
type Listener = Store.Listener
type Pressed = State.Pressed
type Run = Store.Run
type Settings = Store.Settings
type State = State.State
type World = State.World

local Current: State = Store.current
local Previous: State = Store.previous
local Server: State = Store.server
local Held: { Entry } = Store.held
local Spare: { Entry } = Store.spare
local Last: Pressed = Store.last
local Listeners: { Listener } = Store.listeners
local Holding: State.Values = Store.holding

local Predict = {}

--[[
    Starts the owner's prediction, once: settings from the shared table and
    the client settings, the client's world, send, which fires the Move it
    is handed and flushes, and acknowledged, which gives the newest relay
    sequence received and the mask of the 16 before it
--]]

function Predict.start(
	settings: Settings,
	world: World,
	send: (move: Move.Move) -> (),
	acknowledged: () -> (number, number)
)
	if Store.running then
		error("Predict.start runs once, and it has already run", 2)
	elseif type(settings) ~= "table" or type(world) ~= "table" then
		error(`Predict.start takes the settings and the world as tables, not {typeof(settings)} and {typeof(world)}`, 2)
	elseif type(send) ~= "function" or type(acknowledged) ~= "function" then
		error(`Predict.start's send and acknowledged are functions, not {typeof(send)} and {typeof(acknowledged)}`, 2)
	elseif type(settings.sample) ~= "function" or type(settings.look) ~= "function" then
		error("Predict.start takes settings whose sample and look are functions", 2)
	elseif type(settings.delay) ~= "function" then
		error(`Predict.start takes settings whose delay is a function, not a {typeof(settings.delay)}`, 2)
	elseif not (settings.ticks.debt >= 1) then
		error(`Predict.start takes a ticks.debt of at least 1, or no tick ever runs, not {settings.ticks.debt}`, 2)
	end

	-- Count whole Hz in simulation-rate units so a repeating fraction never delays a Move by a tick
	local simulation: number, relay: number = settings.rates.simulation, settings.rates.relay
	local whole: boolean = relay <= simulation and simulation % 1 == 0 and relay % 1 == 0
	Store.running = {
		settings = settings,
		world = world,
		send = send,
		acknowledged = acknowledged,
		limits = { lean = world.settings.lean, headCone = world.settings.headCone },
		share = whole and relay or relay / simulation,
		threshold = whole and simulation or nil,
	}
end

--[[
    Runs the client's clock for a frame: this frame's look read from the
    game, the nudged time added to what is owed, any past the game's time
    debt dropped, a tick for each whole one owed, and the visual error
    offset shrunk at the game's decay. Between two bodies only the command
    numbers run on, a number for each tick owed
--]]

function Predict.frame(dt: number)
	local run: Run? = Store.running
	if not run then
		error(UNSTARTED, 2)
	elseif not (dt >= 0 and dt < math.huge) then
		error(`Predict.frame takes a frame's seconds, finite and 0 or more, not {dt}`, 2)
	end

	-- Between two bodies the numbers still run with the time, so the next body's commands keep the last one's lead
	if not Store.body then
		if Store.numbered then
			Store.clock = math.min(Store.clock + dt / run.world.delta, run.settings.ticks.debt)
			while Store.clock >= 1 do
				Store.clock -= 1
				Store.newest = (Store.newest + 1) % WRAP
			end
		end

		return
	end

	Store.lookYaw, Store.lookPitch, Store.headYaw, Store.headPitch = run.settings.look()

	Store.clock = math.min(Store.clock + dt / run.world.delta * Store.rate, run.settings.ticks.debt)
	while Store.clock >= 1 do
		Store.clock -= 1
		Commands.tick(run)
	end

	-- The share this frame's own time takes off, so the offset shrinks at the same rate whatever the frame rate
	local share: number = 1 - math.exp(-run.settings.smoothing.decay * dt)
	Store.correction = vector.create(
		Math.lerp(Store.correction.x, 0, share),
		Math.lerp(Store.correction.y, 0, share),
		Math.lerp(Store.correction.z, 0, share)
	)
end

--[[
    Reads an OwnerState, the server's state after the last command it ran,
    or an acknowledgment of it. The first OwnerState starts the body, and
    each newer one is held against the prediction, releases the commands it
    acknowledges and holds the clock at its lead. One no newer than the
    last read changes nothing
--]]

function Predict.receive(data: buffer)
	local run: Run? = Store.running
	if not run then
		error(UNSTARTED, 2)
	elseif typeof(data) ~= "buffer" then
		error(`Predict.receive takes an OwnerState's buffer, not a {typeof(data)}`, 2)
	end

	if buffer.len(data) == OWNER_ACK_BYTES then
		Lead.acknowledge(run, data)

		return
	end

	OwnerState.read(data, 0, buffer.len(data), Server, run.settings.layout, run.limits)
	State.copyValues(Holding, Server.held)

	if not Store.body then
		Reconcile.adopt(run)
		Store.lastTick = Server.tick

		return
	elseif Sequence.difference(Server.tick, Store.lastTick) <= 0 then
		return
	end

	Reconcile.reconcile(run)
	Lead.accept(run)
end

--[[
    The drawn body's cleared eye and the look it publishes: the base look
    the game gave this frame, turned by its head offset, so a turn never
    waits for a tick. It errors before the first OwnerState starts a body
--]]

function Predict.eye(): (vector, vector)
	local run: Run? = Store.running
	if not run then
		error(UNSTARTED, 2)
	elseif not Store.body then
		error("Predict.eye has no body until the first OwnerState starts one", 2)
	end

	local cone: number = run.world.settings.headCone

	return Eye.clear(Draw.draw(), run.world),
		Public.look(Store.lookYaw, Store.lookPitch, Store.headYaw, Store.headPitch, cone)
end

--[[
    The body as drawn this frame, the same table until the next call, or
    nil before the first OwnerState starts one
--]]

function Predict.state(): State?
	if not Store.running then
		error(UNSTARTED, 2)
	elseif not Store.body then
		return nil
	end

	return Draw.draw()
end

--[[
    The tick the body is drawn at this frame, a u16 with its fraction:
    between its last two predicted ticks by the clock's fraction, as the
    body is, so a platform placed at it stands where the drawn body stands
    on it. Nil before the first OwnerState starts a body
--]]

function Predict.drawn(): number?
	if not Store.running then
		error(UNSTARTED, 2)
	elseif not Store.body then
		return nil
	end

	local from: number = Previous.tick

	return Math.lerp(from, from + Sequence.difference(Current.tick, from), Store.clock) % WRAP
end

--[[
    Where the feet would end if jump were pressed at the newest predicted
    tick: the search a press runs, from that tick's state in prediction's
    own world, at most once a predicted tick. Nil before the first
    OwnerState, where no press would start a mantle, and when the search
    throws, which it warns of
--]]

function Predict.mantle(): vector?
	local run: Run? = Store.running
	if not run or not Store.body then
		return nil
	end

	if not Store.searched then
		Store.searched = true

		local ran: boolean, answer: unknown = pcall(Mantle.ending, Current, run.world)
		if ran then
			Store.ledge = answer :: vector?
		else
			Store.ledge = nil
			warn(`Predict's mantle search threw on command {Current.command}: {answer}`)
		end
	end

	return Store.ledge
end

--[[
    Holds the item the owner's own held-item fields name, nil for nothing,
    as the relay last gave them: a copy of its own, which the body steps
    with from its next tick and every reset to the server's state keeps,
    since OwnerState never carries it
--]]

function Predict.hold(held: State.Values?)
	if not Store.running then
		error(UNSTARTED, 2)
	elseif held ~= nil and type(held) ~= "table" then
		error(`Predict.hold takes the held-item fields as a table or nil, not a {typeof(held)}`, 2)
	end

	State.copyValues(held or NOTHING, Holding)
	State.copyValues(Holding, Current.held)
	State.copyValues(Holding, Previous.held)
end

--[[
    Ends the body, as when its character dies or the game replaces it, and
    puts prediction back as it was before the first OwnerState: no command
    is kept, no Move goes, nothing is held, and the next OwnerState starts a
    new body as the first did. The command numbers alone run on with the
    time, so the next body sends none again and keeps the lead, and the
    correction callbacks stay connected
--]]

function Predict.reset()
	if not Store.running then
		error(UNSTARTED, 2)
	end

	table.clear(Holding)

	for index: number = #Held, 1, -1 do
		local entry: Entry = Held[index]
		entry.predicted = false
		Held[index] = nil
		table.insert(Spare, entry)
	end

	Store.body = false
	Store.acked = 0
	Store.lastTick = 0
	Store.tickOffset = 0
	Store.trip = nil
	Store.top = nil
	Store.issued = false
	Store.doubt = 0
	Store.searching = false
	Store.moved = false
	Store.landing = false
	Store.easing = false
	Store.floor = 0
	Store.ceiling = math.huge
	Store.limit = 0
	Store.settle = nil
	Store.hold = 0
	Store.rate = 1
	Store.relayDue = 0
	Store.fresh = 0
	Store.correction = vector.zero
	Last.jump = false
	Last.crouch = false
	Last.sprint = false
	Last.aim = false
end

--[[
    Calls back on every replay with the correction's size in studs and
    whether a flag flipped. Returns the closure that disconnects it
--]]

function Predict.onCorrected(callback: Callback): () -> ()
	if type(callback) ~= "function" then
		error(`Predict.onCorrected takes a function, not a {typeof(callback)}`, 2)
	end

	local listener: Listener = { callback = callback, connected = true }
	table.insert(Listeners, listener)

	return function ()
		listener.connected = false

		local index: number? = table.find(Listeners, listener)
		if index then
			table.remove(Listeners, index)
		end
	end
end

-- The frame's sampled base yaw alone for in-place turns, without the head offset
function Predict.baseYaw(): number
	return Store.lookYaw
end

return Predict
