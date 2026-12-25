--[[
    A clip drawn at a time after its keyframe: the target's rig at its own
    state, every other character from the newest samples it had by then, a
    rider on its platform's copy, the footsteps play passes and the speed
--]]

--!strict
--!native
local Render = {}

local Block = require(script.Parent.Parent.Parent.Codec.Block)
local ClientPlatforms = require(script.Parent.Parent.Platforms)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Interpolate = require(script.Parent.Parent.Interpolate)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local RigsTypes = require(script.Parent.Parent.Config.Types.Rigs)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)
local Steps = require(script.Parent.Parent.Rigs.Steps)

local WRAP: number = Constants.U16_VALUES -- The values a u16 tick holds
local RECORD_BYTES: number = Constants.RECORD_BYTES
local WINDOW: number = 8 -- The newest samples a life is drawn from, as the interpolation's ring keeps them
local SEEK: number = 1 -- Seconds a render may move on from the last and still be play, past which it is a seek
local UNSEEN: number = math.huge -- A distance past any draw distance, which puts a rig out of Workspace until it shows

type Drawn = PlaybackTypes.Drawn
type Fall = PlaybackTypes.Fall
type Footstep = Block.Footstep
type Limits = PlaybackTypes.Limits
type Mark = PlaybackTypes.Mark
type Self = PlaybackTypes.Playback
type StepState = State.State
type Track = PlaybackTypes.Track
type World = State.World

-- What a lying character's record is read into, so a render makes no table for it
local Lying: Record.Record = Record.new()

-- The last index of an ascending list whose value is at or before a value, 0 for none, beside the render loop that
-- runs it for every drawn slot, since Luau copies a small function only into a caller in its own file
local function latest(values: { number }, value: number): number
	local low: number = 1
	local high: number = #values
	local found: number = 0

	while low <= high do
		local middle: number = (low + high) // 2

		if values[middle] <= value then
			found = middle
			low = middle + 1
		else
			high = middle - 1
		end
	end

	return found
end

-- The mark a slot shows at a clip tick, the last one that holds by then, nil before its first
local function markAt(marks: { Mark }, clip: number): Mark?
	local low: number = 1
	local high: number = #marks
	local found: Mark? = nil

	while low <= high do
		local middle: number = (low + high) // 2
		local mark: Mark = marks[middle]

		if clip > mark.at or (clip == mark.at and not mark.after) then
			found = mark
			low = middle + 1
		else
			high = middle - 1
		end
	end

	return found
end

--[[
    Draws a sleeper's or a body's state lying at a render time, as the live
    rules do: at the sample at or before it, or along the newest fall that
    arrived by the clip tick, which holds where it lay until its own tick
--]]

local function lie(
	track: Track,
	note: Mark,
	base: number,
	newest: number,
	at: number,
	clip: number,
	limits: Limits,
	into: StepState
): boolean
	local ticks: { number } = track.ticks
	local index: number = newest
	while index >= base and ticks[index] > at do
		index -= 1
	end

	local falls: { Fall } = track.falls
	local fall: Fall? = nil
	for candidate: number = #falls, note.falls, -1 do
		if falls[candidate].at <= clip then
			fall = falls[candidate]
			break
		end
	end

	if index < base and fall == nil then
		return false
	end

	Record.read(track.sampleRecords, (math.max(index, base) - 1) * RECORD_BYTES, Lying, limits)
	StateWord.unpack(Lying.word, into)
	into.platform = Lying.platform

	if fall then
		into.position, into.facing =
			Interpolate.fall(fall.from, fall.fromYaw, fall.to, fall.toYaw, fall.at, at, track.gravity)
	else
		into.position = Lying.position
		into.facing = Lying.yaw
	end

	Interpolate.lying(into)

	return true
end

--[[
    Moves a remote state drawn in its platform's space onto that
    platform's copy as it was last placed, so a rider stands on the
    platform drawn. False while no copy of its platform has a place
--]]

local function ride(state: StepState): boolean
	local id: number = state.platform
	if id == 0 then
		return true
	end

	local copy: vector? = ClientPlatforms.position(id)
	if copy == nil then
		return false
	end

	state.position += copy

	return true
end
Render.ride = ride

-- The aim pitch a look direction gives, radians, up positive
local function pitchOf(look: vector): number
	return math.asin(math.clamp(look.y, -1, 1))
end
Render.pitchOf = pitchOf

--- Draws the clip at once as it stood a time after its keyframe: every
--- character the target was sent at the target's view of them, the target
--- at its own OwnerStates, its eye and look, and the platforms' copies. A
--- time past either end draws that end, and each render depends on its
--- time alone, so play, pause, single steps, slow motion and seeks are the
--- caller's. Forward play raises the footsteps it passes. It ends with
--- the rig pool's frame end, so a render on PreRender moves its rigs in
--- the frame it draws.
--- @method render
--- @within Playback
--- @param time number -- Seconds since the keyframe's tick

function Render.render(self: Self, time: number)
	if self._ended then
		error("playback:render ran after playback:destroy ended the playback", 2)
	elseif type(time) ~= "number" or time - time ~= 0 then
		error(`playback:render takes a finite time in seconds, not {time}`, 2)
	end

	local clamped: number = math.clamp(time, 0, self._length)
	local relay: number = self._rate
	local clip: number = self._start + clamped * relay
	local previous: number? = self._time

	-- 1) Play or a seek: forward play within a second raises the footsteps it passes, and anything else is a seek
	if previous ~= nil then
		local moved: number = clamped - previous

		if moved < 0 or moved > SEEK then
			self._seeked = true
			if self._rigs._steps then
				for slot: number in self._drawn do
					Steps.clear(self._rigs, slot)
				end
			end
		elseif moved > 0 then
			self:_hear(self._start + previous * relay, clip)
		end
	end

	self._time = clamped
	self._renders += 1

	-- 2) The target's view: its drawn tick, the render time, the clip's platforms there and the eye
	local drawn: number, lag: number = self:_timing(clip)
	local at: number = drawn / self._share - lag
	local server: number = drawn + self._offset
	local world: World = self._world
	world.clock = math.floor(server)
	world.tick = world.clock % WRAP
	ClientPlatforms.frame(world, server)

	local target: number? = self:_view(clip, drawn)
	local rigs: RigsTypes.Rigs = self._rigs
	local eye: vector = self._eye
	local own: number? = nil

	-- 3) The target's rig at its own state, as a spectated target's world rig is drawn
	if target ~= nil then
		local slot: number, generation: number = Record.split(target)
		local shown: Drawn? = self:_out(slot, generation, "Player", false, clip)
		own = slot

		if shown then
			if self._watched ~= slot then
				self._watched = slot
				rigs:watch(slot)
			end

			local body: StepState = self._target
			rigs:pose(slot, body, vector.magnitude(body.position - eye), pitchOf(self._look))
			if rigs._steps then
				Steps.clear(rigs, slot)
			end
		end
	end

	-- 4) Every other character open at the clip tick, from the newest samples that had arrived, at the render time
	local limits: Limits = self._limits
	for _, track: Track in self._tracks do
		local slot: number = track.slot
		local note: Mark? = markAt(track.marks, clip)

		if slot ~= own and note and note.open then
			local kept: Drawn? = self:_out(slot, note.generation, note.kind, note.withheld, clip)

			if kept then
				self:_outline(slot, kept, note.kind == "Player")

				local state: StepState = kept.state
				local shown: boolean = false
				local pitch: number = 0
				local headYaw: number = 0
				local headPitch: number = 0
				local newest: number = latest(track.arrivals, clip)
				local base: number = math.max(note.first, newest - WINDOW + 1)
				local count: number = newest - base + 1

				if newest >= note.first then
					if note.kind == "Sleeper" or note.kind == "Body" then
						shown = lie(track, note, base, newest, at, clip, limits, state)
					else
						shown, pitch, headYaw, headPitch = Interpolate.sample(
							track.sampleTicks,
							track.sampleRecords,
							base - 1,
							count - 1,
							count,
							at,
							state
						)
					end
				end

				if shown and ride(state) then
					-- The head offset turns the neck as the live client turns it, held to the head cone
					local cone: number = limits.headCone
					local turnYaw: number = math.rad(math.clamp(headYaw, -cone, cone))
					local turnPitch: number = math.rad(math.clamp(headPitch, -cone, cone))
					rigs:turn(slot, turnYaw, turnPitch)
					rigs:pose(slot, state, vector.magnitude(state.position - eye), pitch, note.kind == "Sleeper")
					if rigs._steps then
						Steps.window(
							rigs,
							slot,
							state,
							track.sampleTicks,
							track.sampleRecords,
							base - 1,
							count - 1,
							count,
							at,
							limits
						)
					end
					kept.shown = true
				elseif kept.shown then
					rigs:pose(slot, state, UNSEEN, 0)
					kept.shown = false
				end
			end
		end
	end

	-- 5) Every rig this render didn't keep goes back to the pool
	for slot: number, kept: Drawn in self._drawn do
		if kept.seen ~= self._renders then
			self:_release(slot, kept)
		end
	end

	-- 6) The pool's frame end, so a render drawn on PreRender moves its rigs in the frame it draws
	rigs:frame()
end

-- Raises each footstep a block brought after one clip tick and by another, oldest first
function Render._hear(self: Self, from: number, to: number)
	local steps: { Footstep } = self._steps
	local ticks: { number } = self._stepTicks
	local heard: (step: Footstep) -> () = self._settings.heard

	for index: number = latest(ticks, from) + 1, #ticks do
		if ticks[index] > to then
			break
		end

		heard(steps[index])
	end
end

--[[
    Sets the pool's track speed once a rendered frame: the clip seconds its
    renders moved over the frame's own, so a pause holds every rig still
    and slow motion slows them, while a seek, a jump past a second or a
    frame of no time keeps the speed it had
--]]

function Render.frame(self: Self, dt: number)
	local time: number? = self._time
	if self._ended or time == nil then
		return
	end

	local framed: number? = self._framed
	local seeked: boolean = self._seeked
	self._framed = time
	self._seeked = false

	if framed == nil or seeked or not (dt > 0) then
		return
	end

	local moved: number = time - framed
	if moved < 0 or moved > SEEK then
		return
	end

	local speed: number = moved / dt
	if speed ~= self._speed then
		self._speed = speed
		self._rigs:setSpeed(speed)
	end
end

return Render
