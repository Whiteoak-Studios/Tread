--[[
    The rig pool's drawing: each slot's rig posed from a state at its
    distance, the owner's turn eased, the frame's end granting what waited
    and moving every posed root at once, and the recoil kicks on its aim
--]]

--!strict
local Draw = {}

local Workspace = game:GetService("Workspace")

local Animate = require(script.Parent.Animate)
local Gates = require(script.Parent.Gates)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local State = require(script.Parent.Parent.Parent.Step.State)
local Ease = require(script.Parent.Ease)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local MOVE_EVENTS: Enum.BulkMoveMode = Enum.BulkMoveMode.FireCFrameChanged -- A placed root fires only its CFrame change
local NEAR: number = 0 -- Studs from the eye the copy is posed at, since the eye is inside it, so at full detail
local LEVEL: number = 0 -- The copy's aim pitch, radians: the torso turns with the camera for other viewers only
local IN_PLACE: number = 0 -- Studs behind the state's place every rig but the copy is drawn

-- The engine draws a long frame when a rig's root that stopped being moved is moved again, and a root written its
-- same CFrame counts as not moved, so a drawn rig standing still has its root this far above its target every
-- other frame, under the step's quantum so nothing but the root's own CFrame shows it
local NUDGE: number = 0.001 -- Studs along the world's Y

type Animated = Animate.Animated
type Collision = State.Collision
type Entry = Types.Entry
type Kick = Types.Kick
type Lod = Types.Lod
type Rigs = Types.Rigs
type State = State.State
type World = State.World

--[[
    The recoil a rig's kicks put on its aim now, in radians of pitch and
    yaw: each eased from its whole size to nothing over its duration through
    the one lerp, summed, with each one past its duration dropped
--]]

local function recoil(kicks: { Kick }): (number, number)
	if #kicks == 0 then
		return 0, 0
	end

	local now: number = os.clock()
	local pitch: number = 0
	local yaw: number = 0

	for index: number = #kicks, 1, -1 do
		local kick: Kick = kicks[index]
		local eased: number = (now - kick.started) / kick.duration

		if eased >= 1 then
			table.remove(kicks, index)
		else
			pitch += Math.lerp(kick.pitch, 0, eased)
			yaw += Math.lerp(kick.yaw, 0, eased)
		end
	end

	return pitch, yaw
end

-- Whether a rig's root joins the frame's move. A rig standing still is moved all the same, but one lying down only to a
-- new target or off the nudge, since a sleeper or a body lies still for as long as it is drawn
local function joins(entry: Entry): boolean
	return not entry.queued and (not entry.lying or not entry.lifts)
end

--[[
    Poses a slot's rig from a step state at its distance from the viewer:
    out of Workspace past the draw distance, and inside it placed by its
    root, playing the state's track, with its lean, its aim held to bend
    and the recoil kicks still easing on it within lod.aim, full detail,
    its head offset and the pitch past bend on its neck within lod.full
    and its feet planted within lod.footIk. Its root
    moves at the frame's end, with every other, and one standing still
    that isn't lying down is moved too, the nudge above its target and back
    on alternate frames, while under perFrame a draw into the Workspace or
    a switch of track past its cap waits for it. A ragdoll is left to its
    physics, and a frozen rig thaws first, its tracks at the pool's speed
    again, then is posed like any other with no draw grant. The local
    player's own first-person copy is posed from the same state
    firstPerson.back studs behind where its world rig stands, along its
    facing, at full detail, leaning with no aim pitch, and both turn to the
    owner's eased facing. Past a rig's first
    draw it makes no table, closure or string; a move, a new aim, lean or
    head offset and a planted foot's cast make the engine's own CFrames
    and results, and joining the frame's move while standing still makes
    none

    @ distance | studs from the viewer's eye to the rig
    @ pitch | the character's aim pitch, radians, up positive
--]]

function Draw.pose(self: Rigs, slot: number, state: State, distance: number, pitch: number)
	local entry: Entry = self:_entry(slot, "pose")
	if slot ~= self._own then
		self:_draw(entry, state, distance, pitch, IN_PLACE, state.facing)
		return
	end

	local facing: number = Ease(self, state.facing)
	self:_draw(entry, state, distance, pitch, IN_PLACE, facing)

	local copy: Entry? = self._copy
	if copy then
		self:_draw(copy, state, NEAR, LEVEL, self._settings.firstPerson.back, facing)
	end
end

-- Draws one rig from a state, turned to the facing given, its root back studs behind the state's place along it
function Draw._draw(
	self: Rigs,
	entry: Entry,
	state: State,
	distance: number,
	pitch: number,
	back: number,
	facing: number
)
	if entry.body or entry.dying then
		return
	end

	-- A frozen rig's first draw thaws it where it stands, already drawn and loaded, so it takes no draw grant. A
	-- landing held still is given the pool's speed here, since a pose gives one its speed only as it starts
	if entry.frozen then
		self:_thaw(entry)

		local animated: Animated? = entry.animated
		if animated then
			Animate.speed(animated, self._speed)
		end
	end

	entry.distance = distance

	if distance > self._drawDistance then
		Gates.drop(self._draws, entry)
		Gates.drop(self._switches, entry)

		if entry.drawn then
			entry.drawn = false
			entry.rig.Parent = nil

			local animated: Animated? = entry.animated
			if animated then
				Animate.stop(animated)
			end
		end

		return
	end

	if not entry.drawn then
		-- Past the cap, the rig waits for the frame's end to put it into the Workspace, with what this draw was handed
		if self._draws.cap ~= nil and not entry.admitted then
			entry.state = state
			entry.pitch = pitch
			entry.back = back
			entry.heading = facing
			Gates.ask(self._draws, entry, distance)

			return
		end

		entry.admitted = false
		entry.drawn = true
		entry.rig.Parent = self:_holder(entry)
	end

	local animated: Animated = entry.animated or self:_animate(entry)

	-- The root's target is where the state's feet are, turned to its facing, once the place changes, and the frame's
	-- end moves it there
	local position: vector = state.position
	local moved: boolean = position ~= entry.placed or facing ~= entry.facing
	if moved then
		entry.placed = position
		entry.facing = facing

		-- Back along the facing is (sin, 0, cos), since the facing's look vector is (-sin, 0, -cos)
		local x: number = position.x + math.sin(facing) * back
		local z: number = position.z + math.cos(facing) * back
		local height: number = position.y + self._rootHeight
		entry.target = CFrame.new(x, height, z) * CFrame.Angles(0, facing, 0)
		entry.raised = nil
		entry.lifts = false
	end

	entry.lying = state.posture == "Downed"
	if joins(entry) then
		entry.queued = true
		table.insert(self._queued, entry)
	end

	local lod: Lod = self._settings.lod
	local full: boolean = distance <= lod.full
	local velocity: vector = state.velocity

	-- Whiteoak TODO: feet plant only while the body stands still; plant each foot through its walk's stance
	-- too, from the foot's own speed, if playtests show feet sliding or floating on slopes and stairs
	local planting: boolean = distance <= lod.footIk
		and state.mode == "Ground"
		and state.posture ~= "Downed"
		and velocity.x == 0
		and velocity.z == 0

	-- The world's casts as they stand at this plant, since the first platform registered wraps them after the start
	-- Whiteoak TODO: a plant meets a moving platform's boxes on the world's tick, the owner's newest predicted one,
	-- up to a tick of the platform's move from the copy drawn; cast against the boxes at the copy's drawn place once
	-- a playtest shows feet off a moving lift
	local collision: Collision = self._collision
	local world: World? = self._world
	if world then
		collision = world.collision
	end

	-- The aim, held to bend with the kicks still easing on top, shows within lod.aim, and within lod.full the head
	-- offset and the pitch past bend, so the head still points along the look
	local aimPitch: number = 0
	local aimYaw: number = 0
	local past: number = 0
	if distance <= lod.aim then
		local bend: number? = self._settings.bend
		local held: number = pitch
		if bend then
			held = math.clamp(pitch, -math.rad(bend), math.rad(bend))
		end

		local kickPitch: number, kickYaw: number = recoil(entry.kicks)
		aimPitch = held + kickPitch
		aimYaw = kickYaw
		past = pitch - held
	end

	local turnYaw: number = 0
	local turnPitch: number = 0
	if full then
		turnYaw = entry.headYaw
		turnPitch = entry.headPitch + past
	end

	Animate.detail(animated, full)
	Animate.pose(animated, state, full, self._speed, world and world.settings)

	-- A switch past the cap waits for the frame's end, which plays it with what this draw was handed
	if animated.wanted then
		entry.state = state
		entry.full = full
		Gates.ask(self._switches, entry, distance)
	end

	Animate.aim(animated, aimPitch, state.lean, aimYaw, turnYaw, turnPitch)
	Animate.plant(animated, entry.target, position.y, self._rootHeight, collision, planting, moved)
end

--[[
    Ends a frame's poses, once after the last, before the frame renders:
    grants the track switches, the draws into the Workspace and the
    ragdolls waiting, each up to its cap, those that waited from frames
    before first and then the nearest, builds the pool toward pool.spare,
    and then moves every root posed since with one BulkMoveTo, a still
    rig's the nudge above its target on alternate frames, and with them
    each frozen rig's root that its poses would have moved, so one frozen
    lying at rest stays unwritten, on the main thread, since BulkMoveTo is
    Unsafe in parallel. Past the rigs it builds and the draws and ragdolls
    it starts, it makes no table, closure or string, and a still rig makes
    its raised CFrame once, at its first raise after its target changes
--]]

function Draw.frame(self: Rigs)
	if self._destroyed then
		return
	end

	Gates.admit(self, self._switches, self._switch)
	Gates.admit(self, self._draws, self._first)
	Gates.admit(self, self._ragdolls, self._start)
	self:_stock()

	-- No pose reaches a frozen rig, so its root is queued here just as its poses would have queued it: a root that
	-- starts or stops being written brings the long frame back, so the freeze changes neither
	local queued: { Entry } = self._queued
	for _, entry: Entry in self._frozen do
		if joins(entry) then
			entry.queued = true
			table.insert(queued, entry)
		end
	end

	self:_move()
end

-- A switch the frame's end granted, posed through Animate's own table with what the rig's draw was handed
function Draw._switch(self: Rigs, entry: Entry)
	local animated: Animated? = entry.animated
	local state: State? = entry.state
	local world: World? = self._world
	if animated and state then
		animated.granted = true
		Animate.pose(animated, state, entry.full, self._speed, world and world.settings)
	end
end

-- A draw into the Workspace the frame's end granted, drawn through the pool's own table with what it was handed
function Draw._first(self: Rigs, entry: Entry)
	local state: State? = entry.state
	if state then
		entry.admitted = true
		self:_draw(entry, state, entry.distance, entry.pitch, entry.back, entry.heading)
		entry.admitted = false
	end
end

--[[
    Moves every root posed since the last move in one BulkMoveTo: to its
    target, or the nudge above it on alternate frames that target holds, a
    rig's first frame on a new target always on it
--]]

function Draw._move(self: Rigs)
	local queued: { Entry } = self._queued
	if #queued == 0 then
		return
	end

	local moved: { BasePart } = self._moved
	local targets: { CFrame } = self._targets
	for index: number, entry: Entry in queued do
		local target: CFrame = entry.target
		if entry.lifts then
			local raised: CFrame = entry.raised or target + Vector3.new(0, NUDGE, 0)
			entry.raised = raised
			target = raised
		end

		moved[index] = entry.root
		targets[index] = target
		entry.queued = false
		entry.lifts = not entry.lifts
	end

	Workspace:BulkMoveTo(moved, targets, MOVE_EVENTS)

	table.clear(queued)
	table.clear(moved)
	table.clear(targets)
end

--[[
    Kicks a slot's drawn rig with a cosmetic recoil: the pitch and yaw join
    its drawn aim from its next pose and ease back to nothing over the
    duration, a kick on one still easing adding to it. A rig out of
    Workspace, a ragdoll and the local player's own take none

    @ yaw | radians off the facing, turning as a facing does
    @ duration | seconds, which the client handle has checked are above 0
--]]

function Draw.kick(self: Rigs, slot: number, pitch: number, yaw: number, duration: number)
	local entry: Entry = self:_entry(slot, "kick")
	if not entry.drawn or entry.body or entry.dying or slot == self._own then
		return
	end

	-- The kicks eased out go first, so a rig kicked while it is not posed holds only those still easing
	recoil(entry.kicks)
	table.insert(entry.kicks, { pitch = pitch, yaw = yaw, started = os.clock(), duration = duration })
end

return Draw
