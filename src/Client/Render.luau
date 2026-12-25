--[[
    One rendered frame of the client: the owner's prediction, the clock and
    the platforms' copies, and every drawn rig posed, outlined while the
    client spectates, with the pool's frame end
--]]

--!strict
local Render = {}

local Callbacks = require(script.Parent.Callbacks)
local ClientPlatforms = require(script.Parent.Platforms)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Constants = require(script.Parent.Parent.Constants)
local Contacts = require(script.Parent.Predict.Contacts)
local Interpolate = require(script.Parent.Interpolate)
local Playback = require(script.Parent.Playback)
local PlaybackTypes = require(script.Parent.Config.Types.Playback)
local Predict = require(script.Parent.Predict)
local RigsTypes = require(script.Parent.Config.Types.Rigs)
local Sequence = require(script.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Step.State)
local Steps = require(script.Parent.Rigs.Steps)
local Types = require(script.Parent.Parent.Types)

local WIRE: number = Constants.U16_VALUES -- The values a u16 wire tick holds

type Playback = PlaybackTypes.Playback
type Self = ClientTypes.Client
type Slot = Types.Slot
type StepState = State.State
type Watch = ClientTypes.Watch
type World = State.World

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire
local warnFrame: (message: unknown) -> () = Callbacks.warnFrame

-- Draws a slot's rig under the spectate outline or out of it, telling the pool only of a change
function Render._outline(self: Self, slot: number, outlined: boolean)
	if (self._outlined[slot] == true) == outlined then
		return
	end

	if outlined then
		self._outlined[slot] = true
	else
		self._outlined[slot] = nil
	end

	self._rigs:outline(slot, outlined)
end

--[[
    Moves the clock on a frame and places every platform's copy. The clock
    follows the tick the owner's body is drawn at, unwrapped, and runs on at
    the simulation rate while it has none, and the world's clock is its
    floor, so every step and replay unwraps its tick against it. The copies
    stand at the owner's drawn tick, a viewed target's while the client
    spectates, or the clock with no body, and a playback places them
    itself. Before the handshake names the server's tick nothing moves
--]]

function Render._place(self: Self, dt: number, viewed: StepState?)
	local started: number? = self._ticks
	if started == nil then
		return
	end

	local world: World = self._world
	local ticks: number = started
	local drawn: number? = Predict.drawn()

	if drawn ~= nil then
		ticks += Sequence.difference(drawn, ticks % WIRE)
	else
		ticks += dt * self._simulation

		-- With no body nothing steps, so the casts outside the step meet the platforms where the clock stands
		world.tick = math.floor(ticks) % WIRE
	end

	self._ticks = ticks
	world.clock = math.floor(ticks)

	if self._playback then
		return
	end

	local at: number = ticks
	local watching: Watch? = self._watching
	if watching and viewed then
		at = ticks + Sequence.difference(watching.tick, ticks % WIRE)
	end

	ClientPlatforms.frame(world, at)
end

--[[
    One rendered frame: the render clock, then the owner's tick and Move,
    the owner's own rig and its first-person copy out once its body starts, a
    spectated target drawn from its feed, the eye every getEye of the frame
    gives, the clock and the platforms' copies, then every drawn rig posed
    at its distance from the eye viewed, a remote one with its record's
    head offset, a remote rider on its platform's copy, each other player
    outlined while the client spectates, and the live players and NPCs
    drawn handed to the owner's prediction to block against, each frozen
    body past the render distance put away, then the pool's frame end,
    which moves every root posed, and the spawn of each kept rig that end
    moved. Optional turn steps read the frame's base look or the actual
    relay records once the rig has been posed. During playback,
    prediction, the render clock and the clock still run on
    live data, unseen, no live rig is drawn and no live body is blocked
    against, and the playback sets its track speed
--]]

function Render._frame(self: Self, dt: number)
	if self._refused then
		return
	end

	self._clock += dt

	-- The render clock moves first, so this frame's commands claim its render time and their Move reports its delay
	Interpolate.frame(dt)
	if not self._playback then
		Contacts.prepare(self._bodies, dt)
	end
	local predicted: boolean = xpcall(Predict.frame, warnFrame, dt)

	local playback: Playback? = self._playback
	if playback then
		table.clear(self._bodies)
		self:_place(dt, nil)
		playback:frame(dt)

		return
	end

	local own: number? = self._own
	local body: StepState? = Predict.state()
	if body then
		self._eye, self._look = Predict.eye()

		if own ~= nil and not self._rigged[own] then
			self:_spawn(own, "Player", self._player, self._outfit or {}, self._held)
		end
	end

	-- The owner's aim pitch from the look it publishes, since its state holds none, before a target's eye replaces it
	local ownPitch: number = Playback.pitchOf(self._look)

	local watching: Watch? = self._watching
	local viewed: StepState? = self:_view()
	self:_place(dt, viewed)

	local target: number? = nil
	if watching and viewed and not watching.died then
		target = watching.slot
		self:_watch(watching)
	end

	local rigs: RigsTypes.Rigs = self._rigs
	local eye: vector = self._eye
	local cone: number = self._limits.headCone
	local bodies: { StepState } = self._bodies
	table.clear(bodies)

	for _, slot: number in self._posed do
		if slot == own then
			-- The pool poses the owner's first-person copy behind its world rig with no aim pitch
			if body then
				rigs:pose(slot, body, vector.magnitude(body.position - eye), ownPitch)
				if rigs._steps then
					if predicted then
						Steps.owner(rigs, slot, body, Predict.baseYaw())
					else
						Steps.clear(rigs, slot)
					end
				end
			end

			continue
		end

		local drawn: Slot = self._rigged[slot]
		if slot == target and viewed then
			rigs:pose(slot, viewed, vector.magnitude(viewed.position - eye), Playback.pitchOf(self._look))
			if rigs._steps then
				Steps.clear(rigs, slot)
			end
			table.insert(bodies, viewed)

			continue
		end

		-- A kept rig still stands frozen where its hide left it, so its outline waits for the frame after its spawn
		drawn.withheld = Interpolate.isWithheld(slot)
		self:_outline(slot, watching ~= nil and drawn.kind == "Player" and self._kept[slot] == nil)

		local state: StepState = self._states[slot]
		local shown: boolean, pitch: number, headYaw: number, headPitch: number = Interpolate.pose(slot, state)
		if not shown or not Playback.ride(state) then
			if rigs._steps then
				Steps.clear(rigs, slot)
			end
			continue
		end

		-- The head offset turns the neck as the published eye adds it, held to the head cone as the owner's is
		local turnYaw: number = math.rad(math.clamp(headYaw, -cone, cone))
		local turnPitch: number = math.rad(math.clamp(headPitch, -cone, cone))
		rigs:turn(slot, turnYaw, turnPitch)
		rigs:pose(slot, state, vector.magnitude(state.position - eye), pitch, drawn.kind == "Sleeper")
		if rigs._steps then
			Steps.live(rigs, slot, state)
		end

		-- A kept rig's first pose since its reveal thaws it, and its spawn waits for the frame's end to move it
		if self._kept[slot] then
			table.insert(self._thawed, slot)
		end

		if drawn.kind == "Player" or drawn.kind == "Npc" then
			table.insert(bodies, state)
		end
	end

	-- A frozen body past the render distance goes back to the pool, as a posed rig past it leaves Workspace
	local reach: number = self._renderDistance
	for slot: number, place: vector in self._stands do
		if not self._rigged[slot] and vector.magnitude(place - eye) > reach then
			self:_despawn(slot)
		end
	end

	-- The pool's end of the frame, after its last pose: what waited past its caps, and every root moved at once
	rigs:frame()

	-- Each kept rig now stands where its slot is drawn, so its spawn is told with the rig its hide left
	local thawed: { number } = self._thawed
	for _, slot: number in thawed do
		local drawn: Slot? = self._rigged[slot]
		local model: Model? = self._kept[slot]
		if drawn and model then
			self._kept[slot] = nil
			self._stands[slot] = nil
			fire(self._spawned, drawn, model)
		end
	end
	table.clear(thawed)
end

return Render
