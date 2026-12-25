--[[
    Places a drawn rig's root and layers its aim, head turn and feet
    on the chosen track, with a turn's waist offset over its planted yaw
--]]

--!strict
--!native
local Animate = require(script.Parent.Animate)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local State = require(script.Parent.Parent.Parent.Step.State)
local Steps = require(script.Parent.Steps)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

type Animated = Animate.Animated
type Collision = State.Collision
type Entry = Types.Entry
type Kick = Types.Kick
type Lod = Types.Lod
type Rigs = Types.Rigs
type State = State.State
type World = State.World

local Placement = {}

--[[
    The recoil a rig's kicks put on its aim now, in radians of pitch and
    yaw: each eased from its whole size to nothing over its duration through
    the one lerp, summed, with each one past its duration dropped
--]]

function Placement.recoil(kicks: { Kick }): (number, number)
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

-- The moving stroke tips forward with horizontal speed, easing at either end. Let the track fade in first, even if
-- a dive carried the swimmer into the water at speed. A vertical rise alone keeps the treading pose
local function swimPitch(self: Rigs, entry: Entry, animated: Animated, state: State): number?
	local degrees: number? = self._settings.swimPitch
	if entry == self._copy then
		degrees = self._settings.firstPerson.swimPitch or degrees
	end
	if not degrees or degrees == 0 then
		return nil
	end

	local stroke: AnimationTrack = animated.tracks.swim
	local velocity: vector = state.velocity
	if animated.playing ~= stroke or (velocity.x == 0 and velocity.z == 0) then
		return nil
	end

	local share: number = math.clamp(stroke.WeightCurrent, 0, 1)
	local world: World? = self._world
	if world then
		local speed: number = math.sqrt(velocity.x * velocity.x + velocity.z * velocity.z)
		share = math.min(share, speed / world.settings.swim)
	end
	return math.rad(degrees) * share * share * (3 - 2 * share)
end

--[[
    Gives the root its target for this frame's move. The copy's distance
    back follows the base look even while the legs stand still. A change
    of offset alone keeps the copy on the same nudge as the world rig
--]]

function Placement.pose(
	self: Rigs,
	entry: Entry,
	animated: Animated,
	state: State,
	pitch: number,
	back: number,
	facing: number
)
	local distance: number = entry.distance
	local twist: number = 0
	local look: number = facing
	if entry.stepping then
		facing, twist, look = Steps.heading(self, entry)
		entry.stepping = nil
	end

	local position: vector = state.position
	local swim: number? = state.mode == "Swim" and swimPitch(self, entry, animated, state) or nil
	local moved: boolean = position ~= entry.placed or facing ~= entry.facing or swim ~= entry.swimPitch
	local offset: number? = back ~= 0 and look or nil
	local shifted: boolean = offset ~= entry.offsetYaw or (offset ~= nil and back ~= entry.offsetBack)
	if moved or shifted then
		entry.placed = position
		entry.facing = facing
		entry.swimPitch = swim
		entry.offsetYaw = offset
		entry.offsetBack = offset and back or nil

		-- Keep the head's rest position on its original vertical axis, so the chest stays behind the eye as the
		-- legs swing back. At horizontal the root lies at the float line, even on a tall rig
		local height: number = self._rootHeight
		if swim then
			local reach: number = math.sin(swim)
			back += self._headHeight * reach
			local world: World? = self._world
			if world then
				height = Math.lerp(height, world.settings.floatDepth, reach)
			end
		end

		local x: number = position.x + math.sin(look) * back
		local z: number = position.z + math.cos(look) * back
		entry.target = CFrame.new(x, position.y + height, z) * CFrame.fromEulerAnglesYXZ(-(swim or 0), facing, 0)
		entry.raised = nil
		if moved then
			entry.lifts = false
		end
	end

	local lod: Lod = self._settings.lod
	local full: boolean = distance <= lod.full
	local velocity: vector = state.velocity

	-- Whiteoak TODO: feet plant only while the body stands still; plant each foot through its walk's stance
	-- too, from the foot's own speed, if playtests show feet sliding or floating on slopes and stairs
	local planting: boolean = distance <= lod.footIk
		and not (animated.steps and animated.steps.active)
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

	-- The aim, held to the bend the hit shapes stop at with the kicks still easing on top, shows within lod.aim, and
	-- the head offset within lod.full
	local aimPitch: number = 0
	local aimYaw: number = 0
	if distance <= lod.aim then
		local kickPitch: number, kickYaw: number = Placement.recoil(entry.kicks)
		aimPitch = math.clamp(pitch, -self._bend, self._bend) + kickPitch
		aimYaw = twist + kickYaw
	end

	local turnYaw: number = 0
	local turnPitch: number = 0
	if full then
		turnYaw = entry.headYaw
		turnPitch = entry.headPitch
	end

	Animate.aim(animated, aimPitch, state.lean, aimYaw, turnYaw, turnPitch)
	Animate.plant(animated, entry.target, position.y, self._rootHeight, collision, planting, moved or shifted)
end

return Placement
