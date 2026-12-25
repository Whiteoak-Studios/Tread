--[[
    A moderator's clip played on the client: its keyframe and tap frames read
    once into what each render draws, and its end, with every other concern's
    methods merged on from the files beside it
--]]

--!strict
--!native
local Playback = {}
Playback.__index = Playback

local Block = require(script.Parent.Parent.Codec.Block)
local Blocks = require(script.Blocks)
local Checkout = require(script.Checkout)
local Clip = require(script.Clip)
local Constants = require(script.Parent.Parent.Constants)
local Feed = require(script.Parent.Parent.Codec.Feed)
local Fields = require(script.Parent.Parent.Codec.Fields)
local Keyframe = require(script.Parent.Parent.Codec.Keyframe)
local Math = require(script.Parent.Parent.Step.Math)
local OwnerState = require(script.Parent.Parent.Codec.OwnerState)
local PlaybackTypes = require(script.Parent.Config.Types.Playback)
local Platforms = require(script.Parent.Parent.Step.Platforms)
local Render = require(script.Render)
local Rules = require(script.Rules)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Step.State)
local Tap = require(script.Parent.Parent.Codec.Tap)
local View = require(script.View)
local World = require(script.Parent.Parent.Step.World)

local WRAP: number = Constants.U16_VALUES -- The values a u16 tick holds
local MILLISECONDS: number = Math.MILLISECONDS -- A second's, which a frame's view lag counts in
local AUTHORED: number = 1 -- The track speed a clip's end gives back, each track's own

type Drawn = PlaybackTypes.Drawn
type Fields = PlaybackTypes.Fields
type Footstep = Block.Footstep
type Layout = Fields.Layout
type Limits = PlaybackTypes.Limits
type Look = Feed.Look
type Owner = PlaybackTypes.Owner
type Parsed = PlaybackTypes.Parsed
type Platform = State.Platform
type Rates = PlaybackTypes.Rates
type Self = PlaybackTypes.Playback
type Settings = PlaybackTypes.Settings
type StepState = State.State
type Track = PlaybackTypes.Track
type World = State.World

-- A command the target stepped, by the simulation tick it ran on, and its look
type Stepped = {
	tick: number,
	look: Look,
}

--[[
    Reads a clip once, its keyframe first and then its observed frames, with
    the withheld frames over the same ticks when given, and builds what
    each render draws from. It errors, the client unchanged, on a first
    buffer that isn't a keyframe of this CODEC_VERSION, declarations that
    hash other than the client's, a frame that isn't one, comes before the
    keyframe or out of order, and a withheld frame with an OwnerState or a
    reveal, hide or footstep entry

    @ settings | the client handle's pool, world and signals for the clip
--]]

function Playback.new(settings: Settings, ticks: { buffer }, withheld: { buffer }?): Self
	if type(ticks) ~= "table" or typeof(ticks[1]) ~= "buffer" then
		error("client:play takes the clip's ticks as a list of buffers, its keyframe first", 0)
	elseif withheld ~= nil and type(withheld) ~= "table" then
		error(`client:play takes the withheld frames as a list of buffers or nil, not a {typeof(withheld)}`, 0)
	end

	local read: boolean, result: any = pcall(Keyframe.read, ticks[1])
	if not read then
		error(`client:play's first buffer isn't a keyframe this client reads: {result}`, 0)
	end

	local keyframe: Keyframe.Keyframe = result
	local layout: Layout = settings.layout
	local hash: number = Fields.hash(layout)
	if keyframe.hash ~= hash then
		local recorded: string = `client:play's clip was recorded with declarations hashing to {keyframe.hash}`
		error(`{recorded}, not this client's {hash}`, 0)
	end

	local limits: Limits = settings.limits
	local rates: Rates = settings.rates
	local share: number = rates.simulation / rates.relay
	local start: number = keyframe.tick
	local observed: { Parsed } = Clip.parse(ticks, 2, start, limits, "frame", false)
	local hidden: { Parsed } = Clip.parse(withheld or {}, 1, start, limits, "withheld frame", true)

	-- 1) The target's OwnerStates, each simulation tick counted on from the first's, which the relay ran after
	local owners: { Owner } = {}
	local ownerTicks: { number } = {}
	local frameTicks: { number } = {}
	local owned: { boolean } = {}
	local byTick: { [number]: Look } = {}

	for _, entry: Parsed in observed do
		table.insert(frameTicks, entry.tick)
		table.insert(owned, entry.frame.owner ~= nil)

		local owner: Tap.Owner? = entry.frame.owner
		if owner then
			local state: StepState = State.new()
			local took: boolean, problem: any =
				pcall(OwnerState.read, owner.data, 0, buffer.len(owner.data), state, layout, limits)
			if not took then
				error(`client:play's frame {entry.index} carries an OwnerState that doesn't read: {problem}`, 0)
			end

			local previous: Owner? = owners[#owners]
			local simulation: number = math.ceil(entry.tick * share)
			if previous then
				simulation = previous.simulation + Sequence.difference(state.tick, previous.state.tick)
			end

			table.insert(owners, {
				tick = entry.tick,
				simulation = simulation,
				lag = owner.lag / MILLISECONDS * rates.relay,
				id = owner.id,
				state = state,
			})
			table.insert(ownerTicks, entry.tick)

			-- The newest look ran on the OwnerState's own tick, and each older one a tick before the last
			for index: number, look: Look in owner.looks do
				byTick[simulation - (index - 1)] = look
			end
		end
	end

	local stepped: { Stepped } = {}
	for tick: number, look: Look in byTick do
		table.insert(stepped, { tick = tick, look = look })
	end
	table.sort(stepped, function (a: Stepped, b: Stepped): boolean
		return a.tick < b.tick
	end)

	local commands: { Look } = {}
	local commandTicks: { number } = {}
	for _, command: Stepped in stepped do
		table.insert(commands, command.look)
		table.insert(commandTicks, command.tick)
	end

	-- 2) The clip's own world, its platforms called at the keyframe's presses
	local live: World = settings.world
	local world: World =
		World.new(live.settings, rates.simulation, settings.collision, live.water, live.rules, false, live.hitShapes)
	for _, platform: Platform in settings.platforms do
		Platforms.add(world, platform)
	end

	-- Whiteoak TODO: a platform called during the clip's window is drawn from the keyframe's presses before it; the
	-- upgrade is the frame carrying the calls sent on its tick, which the clip's world then applies as play passes it
	local reference: number? = nil
	for _, press: Keyframe.Platform in keyframe.platforms do
		if world.platforms[press.id] ~= nil then
			Platforms.call(world, press.id, press.tick)
		end

		if reference == nil or press.tick > reference then
			reference = press.tick
		end
	end

	-- The server's count of the clip's simulation ticks: unwrapped at or after the newest press, else the client's clock
	local first: Owner? = owners[1]
	local counted: number = math.floor(start * share)
	local low: number = counted % WRAP
	if first then
		counted = first.simulation
		low = first.state.tick
	end

	local server: number = counted
	local clock: number? = settings.clock
	if reference ~= nil then
		server = reference + (low - reference) % WRAP
	elseif clock ~= nil then
		server = clock + Sequence.difference(low, clock % WRAP)
	end

	local last: number = start
	local finalFrame: Parsed? = observed[#observed]
	local finalWithheld: Parsed? = hidden[#hidden]
	if finalFrame then
		last = finalFrame.tick
	end
	if finalWithheld and finalWithheld.tick > last then
		last = finalWithheld.tick
	end

	-- Whiteoak TODO: a gravity change during the clip's window draws the falls after it under the keyframe's gravity;
	-- the upgrade is the frame carrying the changes sent on its tick, as for the platforms' calls
	local fields: Fields = {
		_settings = settings,
		_rigs = settings.rigs,
		_world = world,
		_limits = limits,
		_rate = rates.relay,
		_share = share,
		_start = start,
		_gravity = keyframe.gravity,
		_length = (last - start) / rates.relay,
		_offset = server - counted,
		_owners = owners,
		_ownerTicks = ownerTicks,
		_frameTicks = frameTicks,
		_owned = owned,
		_commands = commands,
		_commandTicks = commandTicks,
		_steps = {} :: { Footstep },
		_stepTicks = {} :: { number },
		_tracks = {} :: { Track },
		_tracked = {} :: { [number]: Track },
		_drawn = {} :: { [number]: Drawn },
		_watched = nil :: number?,
		_target = State.new(),
		_eye = settings.eye,
		_look = settings.look,
		_time = nil :: number?,
		_framed = nil :: number?,
		_seeked = false,
		_speed = AUTHORED,
		_renders = 0,
		_ended = false,
	}

	local self: Self = setmetatable(fields, Playback) :: any

	-- 3) Every slot's stretches, samples, falls and parts, the live rules run over the blocks in the order they came
	self:_key(keyframe)

	local observing: number = 1
	local withholding: number = 1
	while observing <= #observed or withholding <= #hidden do
		local seen: Parsed? = observed[observing]
		local beside: Parsed? = hidden[withholding]

		-- At one tick the observed frame comes first, as the relay block goes before the withheld one it rides beside
		if seen and (beside == nil or seen.tick <= beside.tick) then
			for _, block: Tap.Part in seen.frame.blocks do
				self:_relay(block.data, seen.tick, seen.index)
			end

			observing += 1
		elseif beside then
			for _, block: Tap.Part in beside.frame.blocks do
				self:_withheld(block.data, beside.tick, beside.index)
			end

			withholding += 1
		end
	end

	for _, track: Track in self._tracks do
		Rules.settle(track, math.huge)
		self:_pack(track)
	end

	return self
end

--- Ends the playback: every rig it drew goes back to the pool, each one's
--- despawn told, the pool's track speed is set back to each track's own,
--- and the live characters are drawn again. A second call errors.
--- @method destroy
--- @within Playback

function Playback.destroy(self: Self)
	if self._ended then
		error("playback:destroy ends a playback once, and this one has ended", 2)
	end

	self._ended = true

	for slot: number, drawn: Drawn in self._drawn do
		self:_release(slot, drawn)
	end

	if self._speed ~= AUTHORED then
		self._speed = AUTHORED
		self._rigs:setSpeed(AUTHORED)
	end

	self._settings.ended()
end

--- @class Playback
--- A moderator's clip the client plays, from client:play: rendered at the
--- caller's clip time, and ended with destroy.

local _: PlaybackTypes.Own, _: PlaybackTypes.Blocks, _: PlaybackTypes.View, _: PlaybackTypes.Render, _: PlaybackTypes.Checkout =
	Playback, Blocks, View, Render, Checkout
local _: typeof(Blocks), _: typeof(View), _: typeof(Render), _: typeof(Checkout) =
	{} :: PlaybackTypes.Blocks, {} :: PlaybackTypes.View, {} :: PlaybackTypes.Render, {} :: PlaybackTypes.Checkout

-- Each other concern's methods are defined in one file beside this one, and a name defined twice is a bug
local parts: { any } = { Blocks, View, Render, Checkout }

for _, part in parts do
	for name: string, method in part do
		assert(Playback[name] == nil, `Playback.{name} is defined twice`)
		Playback[name] = method
	end
end

return Playback
