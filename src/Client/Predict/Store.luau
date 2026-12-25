--[[
    The owner's prediction's shared state: what start was handed, the body's
    predicted, drawn and server states, the commands held, and the clock's
    scalars, each a field every Predict file reads and writes here
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local Move = require(script.Parent.Parent.Parent.Codec.Move)
local State = require(script.Parent.Parent.Parent.Step.State)

local HELD_LIMIT: number = 256 -- The most commands kept to replay, past the round trip and lead of any playable link

type Command = State.Command
type Layout = Fields.Layout
type Limits = Command.Limits
type Pressed = State.Pressed
type State = State.State
type World = State.World

-- The shared table's ticks the clock reads
export type Ticks = {
	ahead: number, -- How far ahead the server queues a command before it drops it
	leadMin: number, -- The queue the clock holds at the server
	leadMax: number,
	nudge: number, -- The largest share the clock is nudged by
	resync: number, -- How far the lead may drift from the band's middle before the clock snaps
	debt: number, -- The ticks of time debt a frozen client keeps, at least 1
}

-- Each state's correction tolerance, in quanta of a position
export type Tolerances = { Ground: number, Air: number, Swim: number, Ladder: number, Rider: number, Mantle: number }

-- What prediction reads from the shared table and the client settings, and the declarations the handle compiled
export type Settings = {
	rates: { simulation: number, relay: number }, -- Hz
	ticks: Ticks,
	tolerances: Tolerances,
	sample: (command: Command) -> (), -- Fills the command about to be sent with this tick's input
	look: () -> (number, number, number, number), -- This frame's base yaw and pitch, radians, and head offset, degrees
	smoothing: { decay: number, snap: number }, -- The visual error offset's shrink a second, and the size that snaps
	delay: () -> number, -- The interpolation delay remote characters are drawn at now, in seconds
	layout: Layout, -- The game's declarations, compiled
}

-- One command made, kept to repeat in a Move and to replay, with the state predicted after it
export type Entry = {
	command: Command,
	state: State,
	predicted: boolean, -- Whether state holds its prediction
	check: number, -- The hash of that prediction's OwnerState past its first bytes, 0 with none, which its Moves carry
}

-- What start was handed, which every later call reads
export type Run = {
	settings: Settings,
	world: World,
	send: (move: Move.Move) -> (),
	acknowledged: () -> (number, number),
	limits: Limits, -- The step settings' lean limit and head cone, which a command's steps count to
	share: number, -- Credit earned by a simulation tick, even on a hold
	threshold: number?, -- Simulation rate for whole credit, nil for fractional credit measured in Moves
}

export type Callback = (size: number, flagged: boolean) -> ()
export type Listener = { callback: Callback, connected: boolean }

local Store = {
	HELD_LIMIT = HELD_LIMIT,

	running = nil :: Run?,

	-- The body's newest predicted tick, the one before it, the body drawn between them and the server's last state
	current = State.new(),
	previous = State.new(),
	drawn = State.new(),
	server = State.new(),

	held = {} :: { Entry }, -- The commands kept, oldest first, each numbered one past the one before or past a skip
	spare = {} :: { Entry }, -- Released entries, which the next commands reuse
	outgoing = {} :: { Command }, -- The commands the next Move carries, newest first
	checks = {} :: { number }, -- Their checks, by the same positions
	outbound = Move.new(), -- The Move each relay tick encodes into
	scratch = Command.wire(), -- Each sampled command's trip through the wire and back
	written = buffer.create(Constants.MAX_OWNER_STATE), -- Each prediction's OwnerState, written to hash
	last = { jump = false, crouch = false, sprint = false, aim = false } :: Pressed, -- The previous command's levels
	listeners = {} :: { Listener }, -- The correction callbacks, in the order they connected

	body = false, -- Whether an OwnerState has started the body
	newest = 0, -- The newest command number issued, skips included
	numbered = false, -- Whether any body has numbered a command yet, which a later body numbers past
	acked = 0, -- The newest command the server says it ran
	lastTick = 0, -- The server tick of the newest OwnerState read
	tickOffset = 0, -- A command's number less the server tick it runs on
	trip = nil :: number?, -- The commands the client makes in one round trip, once a queue has shown it
	top = nil :: number?, -- The furthest tick the server's queue has reached, its tick plus its depth
	issued = false, -- Whether a command was made since the last OwnerState read, which a trip counts in
	doubt = 0, -- OwnerStates judged in a row whose empty queue the trip puts a lead in
	searching = false, -- Whether an empty queue proved the trip wrong, and the clock searches for its lead
	moved = false, -- Whether that search has moved the clock yet
	landing = false, -- Whether a search that moved the clock just ended, so the next state lifts its lead
	easing = false, -- Whether the clock then eases down to the band's bottom from above
	floor = 0, -- While it searches, the least and the most the round trip in commands can be
	ceiling = math.huge,
	limit = 0, -- The floor past which the search starts again from none
	settle = nil :: number?, -- The first command after a snap, before whose tick the clock judges nothing
	hold = 0, -- Ticks left that issue no command, after a backward snap
	rate = 1, -- The clock's nudged rate
	clock = 0, -- Ticks owed, whose fraction places the drawn body between the last two
	relayDue = 0, -- Credit carried toward the next Move
	fresh = 0, -- Commands made since the last Move
	correction = vector.zero, -- The visual error offset on the drawn body
	lookYaw = 0, -- This frame's base look, radians, and its head offset, degrees
	lookPitch = 0,
	headYaw = 0,
	headPitch = 0,
	ledge = nil :: vector?, -- Where a jump press at the newest predicted tick would end a mantle, nil for none
	searched = false, -- Whether ledge answers for the newest predicted tick

	-- The body's held item as the relay last gave it, which OwnerState never carries, so every reset to the server's
	-- state keeps it
	holding = {} :: State.Values,
}

return Store
