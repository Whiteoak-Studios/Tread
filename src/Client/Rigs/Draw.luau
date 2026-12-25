--[[
    The rig pool's drawing: each slot's rig posed from a state at its
    distance, the owner's turn eased, the frame's end granting what waited
    and moving every posed root at once, and the recoil kicks on its aim
--]]

--!strict
local Draw = {}

local Workspace = game:GetService("Workspace")

local Animate = require(script.Parent.Animate)
local Ease = require(script.Parent.Ease)
local Gates = require(script.Parent.Gates)
local Placement = require(script.Parent.Placement)
local State = require(script.Parent.Parent.Parent.Step.State)
local Steps = require(script.Parent.Steps)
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
type Entry = Types.Entry
type Rigs = Types.Rigs
type State = State.State
type World = State.World

-- Whether a rig's root joins the frame's move. A rig standing still is moved all the same, but one lying down only to a
-- new target or off the nudge, since a sleeper or a body lies still for as long as it is drawn
local function joins(entry: Entry): boolean
	return not entry.queued and (not entry.lying or not entry.lifts)
end

--[[
    Poses a slot's rig from a step state at its distance from the viewer:
    out of Workspace past the draw distance, and inside it placed by its
    root, playing the state's track, with its lean, its aim held to the
    hit shapes' bend, the pitch past it dropped, and the recoil kicks still
    easing on it within lod.aim, full detail and its head offset on its
    neck within lod.full, and its feet planted within lod.footIk. Its root
    moves at the frame's end, with every other, and one standing still
    that isn't lying down is moved too, the nudge above its target and back
    on alternate frames, while under perFrame a draw into the Workspace or
    a switch of track past its cap waits for it. A ragdoll is left to its
    physics, and a frozen rig thaws first, its tracks at the pool's speed
    again, then is posed like any other with no draw grant. The local
    player's own first-person copy is posed from the same state
    firstPerson.back studs behind where its world rig stands, at full
    detail, leaning with no aim pitch. Both take the same eased facing or
    the same idle step. The copy stays behind the base look during a step.
    A move, a new aim, lean or head offset and a planted foot's cast make
    the engine's own CFrames and results, and joining the frame's move
    while standing still makes none

    @ distance | studs from the viewer's eye to the rig
    @ pitch | the character's aim pitch, radians, up positive
    @ sleeping | whether the downed clip must keep looping, even in a fall
--]]

function Draw.pose(self: Rigs, slot: number, state: State, distance: number, pitch: number, sleeping: boolean?)
	local entry: Entry = self:_entry(slot, "pose")
	entry.sleeping = sleeping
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

	local world: World? = self._world
	local full: boolean = distance <= self._settings.lod.full
	Animate.detail(animated, full)
	Animate.pose(animated, state, full, self._speed, world and world.settings, entry.sleeping)

	-- A switch past the cap waits for the frame's end, which plays it with what this draw was handed
	if animated.wanted then
		entry.state = state
		entry.full = full
		Gates.ask(self._switches, entry, distance)
	end

	-- Idle turns observe this frame's base look or confirmed samples after the pose
	if self._steps and Steps.idle(self, entry, state) then
		entry.stepping = state
		entry.pitch = pitch
		entry.back = back
		entry.heading = facing
	else
		entry.stepping = nil
		Placement.pose(self, entry, animated, state, pitch, back, facing)
	end

	entry.lying = state.posture == "Downed"
	if joins(entry) then
		entry.queued = true
		table.insert(self._queued, entry)
	end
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
    Unsafe in parallel. Past new rigs, draws, ragdolls and a turn's
    completion callback it makes no table, closure or string. A still rig makes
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
	if animated and not animated.wanted and animated.steps then
		Steps.grant(self, entry)
	elseif animated and state then
		animated.granted = true
		Animate.pose(animated, state, entry.full, self._speed, world and world.settings, entry.sleeping)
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
		local state: State? = entry.stepping
		if state and entry.drawn and not entry.frozen and entry.animated then
			Placement.pose(self, entry, entry.animated, state, entry.pitch, entry.back, entry.heading)
		end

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
	Placement.recoil(entry.kicks)
	table.insert(entry.kicks, { pitch = pitch, yaw = yaw, started = os.clock(), duration = duration })
end

return Draw
