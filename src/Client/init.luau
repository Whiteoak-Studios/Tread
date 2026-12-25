--[[
    Tread's client handle a game starts once: its start, wiring prediction,
    interpolation and the rig pool to Tread's own Volt scope, the owner's
    reads, and every other concern's methods merged on from beside it
--]]

--!strict
local Client = {}
Client.__index = Client

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VRService = game:GetService("VRService")
local Workspace = game:GetService("Workspace")

local Block = require(script.Parent.Codec.Block)
local Callbacks = require(script.Callbacks)
local ClientTypes = require(script.Config.Types.Client)
local Clips = require(script.Clips)
local Config = require(script.Parent.Config)
local TurnSteps = require(script.Parent.Config.TurnSteps)
local Course = require(script.Course)
local Deaths = require(script.Deaths)
local Display = require(script.Display)
local Engine = require(script.Parent.Step.Engine)
local Feed = require(script.Parent.Codec.Feed)
local Fields = require(script.Parent.Codec.Fields)
local Interpolate = require(script.Interpolate)
local Messages = require(script.Messages)
local Move = require(script.Parent.Codec.Move)
local PlaybackTypes = require(script.Config.Types.Playback)
local Predict = require(script.Predict)
local Public = require(script.Parent.Step.Public)
local Reliable = require(script.Parent.Codec.Reliable)
local Render = require(script.Render)
local Rigs = require(script.Rigs)
local RigsTypes = require(script.Config.Types.Rigs)
local Signals = require(script.Signals)
local Spawns = require(script.Spawns)
local Spectate = require(script.Spectate)
local State = require(script.Parent.Step.State)
local Steps = require(script.Rigs.Steps)
local Traffic = require(script.Traffic)
local Types = require(script.Parent.Types)
local World = require(script.Parent.Step.World)

local AHEAD: vector = vector.create(0, 0, -1) -- The look before the owner has a body, along -Z as a yaw of 0 looks

-- The frame's render step runs just ahead of a camera bound at Camera priority, and Roblox runs every render step
-- before any PreRender connection, so a camera in either place reads this frame's eye
local FRAME_PRIORITY: number = Enum.RenderPriority.Camera.Value - 1

type ClientSettings = Config.ClientSettings
type Collision = State.Collision
type Despawned = ClientTypes.Despawned
type Fields = ClientTypes.Fields
type Heard = ClientTypes.Heard
type Kind = Block.Kind
type Limits = ClientTypes.Limits
type Platform = State.Platform
type Playback = PlaybackTypes.Playback
type PublicState = Public.State
type Self = ClientTypes.Client
type Shared = Config.Shared
type Slot = Types.Slot
type Spawned = ClientTypes.Spawned
type StepState = State.State
type Teleported = ClientTypes.Teleported
type Values = State.Values
type Watch = ClientTypes.Watch
type World = State.World

local Started: boolean = false

-- warn read through this file's own environment at each call, the one warn every warning of the handle goes through
local function warnHere(message: string)
	warn(message)
end

--[[
    The character draw distance for this device's class: a console's when
    the screen is a television's, a desktop's with no touch or with a
    keyboard, a phone's on a small touch screen and a tablet's on any other
--]]

local function drawDistance(distances: index<ClientSettings, "drawDistance">): number
	if GuiService:IsTenFootInterface() then
		return distances.console
	elseif not UserInputService.TouchEnabled or UserInputService.KeyboardEnabled then
		return distances.desktop
	elseif GuiService.ViewportDisplaySize == Enum.DisplaySize.Small then
		return distances.phone
	end

	return distances.tablet
end

--- Starts Tread's client, once: checks the shared table and the client
--- settings, starts the owner's prediction, the remote interpolation and
--- the rig pool, and connects Tread's own Volt scope, whose handshake goes
--- out at once. It never yields, and the server's hash of its shared table
--- must match this one's before the client reads a character or sends a
--- Move, so a client with other declarations or values never plays.
--- @function start
--- @within Client
--- @client
--- @param shared Shared -- The table both entry points take
--- @param client ClientSettings -- The client's own settings
--- @return Client -- The handle the game holds

function Client.start(shared: Shared, client: ClientSettings): Self
	if Started then
		error("Tread's client starts once a client, and it has already started", 2)
	end

	local pair: TurnSteps.Pair? = Config.client(shared, client)
	local layout: Fields.Layout = Fields.compile(shared.fields)

	local player: Player? = Players.LocalPlayer
	if not player then
		error("Tread's client starts on a client, where Players.LocalPlayer is set", 2)
	end

	local collision: Collision = Engine.casts(shared.collision)
	local world: World =
		World.new(shared.step, shared.rates.simulation, collision, shared.water, shared.rules, false, shared.hitShapes)
	local renderDistance: number = drawDistance(client.drawDistance)
	local rigs: RigsTypes.Rigs = Rigs.new(client, renderDistance, collision, world, pair)

	Started = true
	Callbacks.warn = warnHere

	local limits: Limits = { lean = shared.step.lean, headCone = shared.step.headCone }
	Interpolate.start(client.interpolation, shared.rates, limits, layout, world)

	local Network = require(script.Parent.Network.Client)

	-- Volt's Move carries the fields as they are, and the scope sends only when it flushes
	local function send(move: Move.Move)
		Network.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
		Network.flush()
	end

	Predict.start({
		rates = shared.rates,
		ticks = shared.ticks,
		tolerances = shared.tolerances,
		sample = client.sample,
		look = client.look,
		smoothing = client.smoothing,
		delay = Interpolate.delay,
		layout = layout,
	}, world, send, Interpolate.received)

	local fields: Fields = {
		_player = player,
		_hash = Config.hash(shared),
		_verified = false,
		_refused = false,
		_world = world,
		_collision = collision,
		_rigs = rigs,
		_renderDistance = renderDistance,
		_sendView = Network.View.fire,
		_stats = Network.stats,
		_layout = layout,
		_rates = shared.rates,
		_simulation = shared.rates.simulation,
		_limits = limits,
		_radius = client.bodies.radius,
		_late = client.bodies.late,
		_own = nil :: number?,
		_generation = 0,
		_outfit = nil :: Values?,
		_held = nil :: Values?,
		_rigged = {} :: { [number]: Slot },
		_models = {} :: { [number]: Model },
		_deaths = {} :: { [number]: number },
		_kept = {} :: { [number]: Model },
		_stands = {} :: { [number]: vector },
		_thawed = {} :: { number },
		_posed = {} :: { number },
		_outlined = {} :: { [number]: true },
		_states = {} :: { [number]: StepState },
		_bodies = {} :: { StepState },
		_eye = vector.zero,
		_look = AHEAD,
		_clock = 0,
		_ticks = nil :: number?,
		_calls = {} :: { [number]: { number } },
		_platforms = {} :: { [number]: Platform },
		_playback = nil :: Playback?,
		_watching = nil :: Watch?,
		_feedRead = Feed.new(),
		_public = Public.new(),
		_spawned = {} :: { [{ nil }]: Spawned },
		_despawned = {} :: { [{ nil }]: Despawned },
		_heard = {} :: { [{ nil }]: Heard },
		_teleported = {} :: { [{ nil }]: Teleported },
	}

	local handle: Self = setmetatable(fields, Client) :: any

	World.setBodies(world, handle._bodies)

	-- Every connection below lives for the client session
	if rigs._steps then
		Predict.onCorrected(function ()
			Steps.clear(rigs, rigs._own)
		end)
	end

	Network.Shared.on(function (hash: number, tick: number)
		handle:_handshake(hash, tick)
	end)

	Network.Platform.on(function (id: number, tick: number)
		handle:_call(id, tick)
	end)

	Network.Gravity.on(function (gravity: number, tick: number)
		handle:_gravity(gravity, tick)
	end)

	Network.Teleported.on(function (facing: number)
		handle:_teleport(facing)
	end)

	Network.Slots.on(function (entries: { Reliable.Entry })
		handle:_slots(entries)
	end)

	Network.Death.on(function (character: number, body: number, pushX: number, pushY: number, pushZ: number)
		handle:_death(character, body, pushX, pushY, pushZ)
	end)

	Network.Spectate.on(function (target: number?, tick: number)
		handle:_spectate(target, tick)
	end)

	Network.Relay.on(function (data: buffer)
		if handle._verified then
			Interpolate.receive(data)
		end
	end)

	Network.Withheld.on(function (data: buffer)
		if handle._verified then
			Interpolate.withheld(data)
		end
	end)

	Network.Owner.on(function (data: buffer)
		if handle._verified and handle._own ~= nil then
			Predict.receive(data)
		end
	end)

	Network.Feed.on(function (data: buffer)
		if handle._verified then
			handle:_feed(data)
		end
	end)

	Interpolate.onReveal(function (slot: number, kind: Kind, occupant: Instance?, outfit: Values, held: Values?)
		handle:_reveal(slot, kind, occupant :: Player?, outfit, held)
	end)

	Interpolate.onHide(function (slot: number, frozen: boolean)
		handle:_hide(slot, frozen)
	end)

	Interpolate.onDress(function (slot: number, outfit: Values)
		handle:_dress(slot, outfit)
	end)

	Interpolate.onHold(function (slot: number, held: Values?)
		handle:_hold(slot, held)
	end)

	Interpolate.onFootstep(function (step: Block.Footstep)
		handle:_footstep(step)
	end)

	RunService:BindToRenderStep("TreadFrame", FRAME_PRIORITY, function (dt: number)
		handle:_frame(dt)
	end)

	-- An opted-in game finishes its camera before Last. A single view cannot check both eyes in VR.
	if client.firstPerson.headShadow then
		RunService:BindToRenderStep("TreadHeadShadow", Enum.RenderPriority.Last.Value, function ()
			local own: boolean = not handle._watching and not handle._playback and not handle._refused
			rigs._firstPerson:shadow(own and not VRService.VREnabled and Workspace.CurrentCamera or nil)
		end)
	end

	-- The scope's handshake goes out with the first flush
	Network.flush()

	return handle
end

--- Gives the game an independent reader for its network display. Call it
--- once when shown and again at each refresh for Tread's Volt packets and
--- decimal kilobits per second in each direction. Only the encoded packet
--- buffers count. The first read and a counter reset give nil, "sampling".
--- Missing counters give nil, "unavailable". Drop the reader when hidden.
--- @method networkStats
--- @within Client
--- @return NetworkReader -- A function giving the rates or a reason

function Client.networkStats(self: Self): Types.NetworkReader
	return Traffic.reader(self._stats)
end

--- The local character's state as drawn this frame, the same table until
--- the next call, or nil while it has no body.
--- @method getState
--- @within Client
--- @return State? -- Its state, or nil

function Client.getState(self: Self): PublicState?
	local body: StepState? = Predict.state()
	if not body then
		return nil
	end

	local eye: vector, look: vector = Predict.eye()
	Public.fill(self._public, body, self._world, eye, look)

	return self._public
end

--- Where the feet would end if jump were pressed now: the point on the
--- ledge's top a mantle from the owner's newest predicted tick would end
--- at, or nil when a press would start none or before the owner has a
--- body, for the game's mantle prompt. It runs the press's own ledge
--- search at most once a predicted tick, and never throws.
--- @method getMantle
--- @within Client
--- @return Vector3? -- Where the feet would end, or nil

function Client.getMantle(self: Self): Vector3?
	local ending: vector? = Predict.mantle()
	if ending == nil then
		return nil
	end

	return Engine.toVector3(ending)
end

--- @class Client
--- The client handle a game holds once Tread's client has started: the
--- eye, other characters' recoil kicks, the state, the render time and
--- distance, where a mantle would end, the local player's own body on
--- their screen, ladders, platforms, a moderator's clips and the client's
--- signals.

local _: ClientTypes.Own, _: ClientTypes.Messages, _: ClientTypes.Course, _: ClientTypes.Deaths, _: ClientTypes.Spectate, _: ClientTypes.Spawns, _: ClientTypes.Render, _: ClientTypes.Display, _: ClientTypes.Clips, _: ClientTypes.Signals =
	Client, Messages, Course, Deaths, Spectate, Spawns, Render, Display, Clips, Signals
local _: typeof(Messages), _: typeof(Course), _: typeof(Deaths), _: typeof(Spectate), _: typeof(Spawns), _: typeof(Render), _: typeof(Display), _: typeof(Clips), _: typeof(Signals) =
	{} :: ClientTypes.Messages,
	{} :: ClientTypes.Course,
	{} :: ClientTypes.Deaths,
	{} :: ClientTypes.Spectate,
	{} :: ClientTypes.Spawns,
	{} :: ClientTypes.Render,
	{} :: ClientTypes.Display,
	{} :: ClientTypes.Clips,
	{} :: ClientTypes.Signals

-- Each other concern's methods are defined in one file beside this one, and a name defined twice is a bug
local parts: { any } = { Messages, Course, Deaths, Spectate, Spawns, Render, Display, Clips, Signals }

for _, part in parts do
	for name: string, method in part do
		assert(Client[name] == nil, `Client.{name} is defined twice`)
		Client[name] = method
	end
end

return Client
