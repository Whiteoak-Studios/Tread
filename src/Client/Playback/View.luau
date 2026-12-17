--[[
    The target's view of a clip: its drawn tick and view lag at a clip tick,
    the render time every other character is drawn at, and the target's
    state, eye and look between its two OwnerStates
--]]

--!strict
--!native
local View = {}

local Clip = require(script.Parent.Clip)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Eye = require(script.Parent.Parent.Parent.Step.Eye)
local Feed = require(script.Parent.Parent.Parent.Codec.Feed)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local Public = require(script.Parent.Parent.Parent.Step.Public)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)

local YAW_STEPS: number = Constants.YAW_SCALE -- Steps a radian of facing, the units Sequence wraps

type Look = Feed.Look
type Owner = PlaybackTypes.Owner
type Self = PlaybackTypes.Playback
type StepState = State.State
type World = State.World

--[[
    The target's drawn simulation tick at a clip tick, in the clip's own
    count, and its view lag in relay ticks: between the two OwnerStates
    around it, and on at the simulation rate before the first and past the
    last, the clip tick's own count with no OwnerState at all
--]]

function View._timing(self: Self, clip: number): (number, number)
	local owners: { Owner } = self._owners
	local count: number = #owners
	local share: number = self._share
	if count == 0 then
		return clip * share, 0
	end

	local index: number = Clip.latest(self._ownerTicks, clip)
	if index == 0 then
		local first: Owner = owners[1]
		return first.simulation - (first.tick - clip) * share, first.lag
	elseif index == count then
		local last: Owner = owners[count]
		return last.simulation + (clip - last.tick) * share, last.lag
	end

	local older: Owner = owners[index]
	local newer: Owner = owners[index + 1]
	local t: number = (clip - older.tick) / (newer.tick - older.tick)

	return Math.lerp(older.simulation, newer.simulation, t), Math.lerp(older.lag, newer.lag, t)
end

--[[
    The render time every other character is drawn at for a clip tick, in
    relay ticks: the target's drawn tick in relay time less its view lag,
    the time the server's hit judgment rewinds that command's shots to
--]]

function View._at(self: Self, clip: number): number
	local drawn: number, lag: number = self:_timing(clip)

	return drawn / self._share - lag
end

--[[
    The first clip tick at or after a hide's tick whose render time reaches
    it, which closes the stretch the hide waits on. The render time runs
    straight between each two OwnerStates and at the clip's own rate past
    the last, so it is found on the first stretch of it that reaches the tick
--]]

function View._reach(self: Self, tick: number): number
	local low: number = tick
	local reached: number = self:_at(low)
	if reached >= tick then
		return low
	end

	local ownerTicks: { number } = self._ownerTicks
	for index: number = Clip.latest(ownerTicks, low) + 1, #ownerTicks do
		local high: number = ownerTicks[index]
		local at: number = self:_at(high)

		if at >= tick then
			return low + (tick - reached) * (high - low) / (at - reached)
		end

		low = high
		reached = at
	end

	return low + (tick - reached)
end

--[[
    Draws a state between two OwnerStates over the share t of the time
    between them: their position, velocity, facing on the shortest arc,
    lean and eased eye height, never across a teleport or a change of
    platform, where the older holds until the newer's time. Gives the share
    it drew at, 1 at the newer from t of 1 on and 0 holding the older

    @ t | the share of the time from older to newer, 0 or more
--]]

local function between(older: StepState, newer: StepState, t: number, into: StepState): number
	if t >= 1 then
		State.copy(newer, into)
		return 1
	end

	State.copy(older, into)
	if older.epoch ~= newer.epoch or older.platform ~= newer.platform then
		return 0
	end

	local from: vector = older.position
	local to: vector = newer.position
	local moving: vector = older.velocity
	local moved: vector = newer.velocity
	local fromYaw: number = older.facing * YAW_STEPS
	local toYaw: number = fromYaw + Sequence.difference(newer.facing * YAW_STEPS, fromYaw)

	into.position = vector.create(Math.lerp(from.x, to.x, t), Math.lerp(from.y, to.y, t), Math.lerp(from.z, to.z, t))
	into.velocity =
		vector.create(Math.lerp(moving.x, moved.x, t), Math.lerp(moving.y, moved.y, t), Math.lerp(moving.z, moved.z, t))
	into.facing = (Math.lerp(fromYaw, toYaw, t) % Constants.ANGLE_STEPS) / YAW_STEPS
	into.lean = Math.lerp(older.lean, newer.lean, t)
	into.eyeHeight = Math.lerp(older.eyeHeight, newer.eyeHeight, t)

	return t
end
View.between = between

--[[
    Draws the target and its eye at a clip tick from the two OwnerStates
    around it, its look the newest stepped command's at or before the drawn
    tick, and gives the target's character while the newest frame by then
    carries its OwnerState; before the first OwnerState the eye stays where
    it was last drawn and nil is given
--]]

function View._view(self: Self, clip: number, drawn: number): number?
	local owners: { Owner } = self._owners
	local index: number = Clip.latest(self._ownerTicks, clip)
	if index == 0 then
		return nil
	end

	local older: Owner = owners[index]
	local newer: Owner? = owners[index + 1]
	local target: StepState = self._target
	if newer and newer.id == older.id then
		between(older.state, newer.state, (clip - older.tick) / (newer.tick - older.tick), target)
	else
		State.copy(older.state, target)
	end

	local world: World = self._world
	local cone: number = world.settings.headCone
	local stepped: number = Clip.latest(self._commandTicks, math.floor(drawn))
	self._eye = Eye.clear(target, world)

	if stepped > 0 then
		local look: Look = self._commands[stepped]
		self._look = Public.look(look.yaw, look.pitch, look.headYaw, look.headPitch, cone)
	else
		self._look = Public.look(target.facing, 0, 0, 0, cone)
	end

	if not self._owned[Clip.latest(self._frameTicks, clip)] then
		return nil
	end

	return older.id
end

-- The eye and look the last render drew, or where the eye was before any drew one
function View.eye(self: Self): (vector, vector)
	return self._eye, self._look
end

return View
