--[[
    What a drawn rig plays: one track per locomotion state, loaded once, the
    one a step state picks at the pool's speed times its pace and the markers
    its tracks reach, with its legs' bend and each draw's settings merged on
--]]

--!strict
--!native
local AnimationClipProvider = game:GetService("AnimationClipProvider")

local Bend = require(script.Bend)
local Merge = require(script.Parent.Parent.Parent.Functions.Merge)
local Pace = require(script.Pace)
local Stance = require(script.Stance)
local State = require(script.Parent.Parent.Parent.Step.State)
local Turns = require(script.Parent.Turns)
local Types = require(script.Parent.Parent.Config.Types.Animate)

local INSTANT: number = 0 -- Seconds a stop fades over, so the pose drops at once
local AUTHORED: number = 1 -- A track's speed as it was authored
local HELD: number = 0 -- A track's speed while it holds its pose
local ROOT: string = "Root" -- The joint the legs hang from, between the root part and the hips

-- The locomotion states Tread plays, each one Animation in the game's animations map
local STATES: { string } = {
	"idle",
	"walk",
	"sprint",
	"crouchIdle",
	"crouchWalk",
	"jump",
	"fall",
	"land",
	"swimIdle",
	"swim",
	"climb",
	"mantle",
	"downed",
	"crawl",
}

-- The crouch slide's state, loaded where the game's map gives it, which the client's check requires with a slide
local SLIDE: string = "slide"

-- The still tracks on the ground a landing plays into, since one played over a gait blends into its stride
local STILL: { [string]: boolean } = {
	idle = true,
	crouchIdle = true,
	downed = true,
}

type State = State.State
type Step = State.Settings

-- The types callers name through Animate, which its types file holds
export type Animations = Types.Animations
export type Fire = Types.Fire
export type Frame = Types.Frame
export type Place = Types.Place
export type Leg = Types.Leg
export type Animated = Types.Animated

local Animate = {}

--[[
    Errors naming the first state the game's animations map gives no
    Animation for
--]]

function Animate.check(animations: Animations)
	for _, state: string in STATES do
		local animation: Animation? = animations[state]
		if typeof(animation) ~= "Instance" or not animation:IsA("Animation") then
			error(`The animations map gives no Animation for {state}`, 3)
		end
	end
end

--[[
    Loads every state's track once onto a rig in Workspace, the crouch
    slide's where the map gives it, with its legs unplanted until a pose
    plants them

    @ joints | the rig's own joint instances, by logical name
    @ fire | what each marker a track reaches calls once watch connects it
--]]

function Animate.load(
	rig: Model,
	joints: { [string]: AnimationConstraint },
	animations: Animations,
	places: { Place },
	fire: Fire
): Animated
	local controller: Instance? = rig:FindFirstChildOfClass("AnimationController")
		or rig:FindFirstChildOfClass("Humanoid")
	local animator: Animator? = controller and controller:FindFirstChildOfClass("Animator")
	if not controller or not animator then
		error(`The rig {rig:GetFullName()} has no animation host with an Animator`, 2)
	end

	local tracks: { [string]: AnimationTrack } = {}
	for _, state: string in STATES do
		tracks[state] = animator:LoadAnimation(animations[state])
	end

	local slide: Animation? = animations[SLIDE]
	if slide then
		tracks[SLIDE] = animator:LoadAnimation(slide)
	end

	-- A landing plays once over a still track, whatever its animation was authored as
	local land: AnimationTrack = tracks.land
	land.Looped = false

	return {
		animator = animator,
		tracks = tracks,
		playing = nil,
		waits = false,
		granted = false,
		wanted = false,
		speed = AUTHORED,
		pace = AUTHORED,
		rate = AUTHORED,
		still = false,
		land = land,
		lands = nil,
		waist = joints.Waist,
		neck = joints.Neck,
		root = joints[ROOT],
		pitch = 0,
		yaw = 0,
		lean = 0,
		tilt = CFrame.identity,
		tilted = false,
		headYaw = 0,
		headPitch = 0,
		turn = CFrame.identity,
		turned = false,
		detailed = false,
		planted = false,
		legs = Stance.legs(joints, places),
		connections = {},
		watched = {},
		fire = fire,
	}
end

--[[
    The state a step state's track is named for. The mode picks first, then
    the posture, and idle and walk come from the horizontal speed
--]]

local function choose(state: State): string
	local velocity: vector = state.velocity
	local moving: boolean = velocity.x ~= 0 or velocity.z ~= 0
	local mode: string = state.mode

	if mode == "Mantle" then
		return "mantle"
	elseif mode == "Slide" then
		return SLIDE
	elseif mode == "Ladder" then
		return "climb"
	elseif mode == "Swim" then
		return moving and "swim" or "swimIdle"
	elseif mode == "Air" then
		return velocity.y > 0 and "jump" or "fall"
	end

	local posture: string = state.posture
	if posture == "Downed" then
		return moving and "crawl" or "downed"
	elseif posture == "Crouch" then
		return moving and "crouchWalk" or "crouchIdle"
	elseif moving then
		return state.sprint and "sprint" or "walk"
	end

	return "idle"
end
Animate.choose = choose

-- Force the sleeper's loop during a fall too. Other uses of the track keep its authored setting
local function sleep(animated: Animated, sleeping: boolean?)
	local saved: boolean? = animated.downLoop
	if sleeping and saved == nil then
		local downed: AnimationTrack = animated.tracks.downed
		animated.downLoop = downed.Looped
		downed.Looped = true
		if animated.playing == downed and not downed.IsPlaying then
			downed:Play()
			animated.rate = AUTHORED
		end
	elseif not sleeping and saved ~= nil then
		animated.tracks.downed.Looped = saved
		animated.downLoop = nil
	end
end

-- Gives the playing track the speed it runs at, the pool's times its pace, or none while it holds its pose, telling it
-- only of a change
local function run(animated: Animated)
	local playing: AnimationTrack? = animated.playing
	if not playing then
		return
	end

	local rate: number = animated.speed * animated.pace
	if animated.still then
		rate = HELD
	end

	if rate ~= animated.rate then
		playing:AdjustSpeed(rate)
		animated.rate = rate
	end
end

--[[
    Plays the track the state picks, fading from the one before, at the
    pool's track speed, holds a climb still while the climber is, and plays
    a landing once when the state's land counter moves while the rig is
    drawn at full detail and the track picked is a still one on the ground,
    stopping it once the track picked is any other, so a landing never
    plays over a gait. On a rig whose switches wait, a switch from one
    track to another keeps the one playing until the pool grants it, while
    a rig's first track plays at once. Given the step's settings, a gait
    track plays at its pace too, and a track kept while its switch waits
    plays at the pace of the one picked

    @ speed | the pool's track speed, a share of each track's authored speed, 1 unless given
    @ step | the step's settings, whose stance speeds pace the gaits. With none every track's pace is 1
    @ sleeping | forces the prone track to loop until the sleeper wakes or leaves
--]]

function Animate.pose(animated: Animated, state: State, full: boolean, speed: number?, step: Step?, sleeping: boolean?)
	if sleeping or animated.downLoop ~= nil then
		sleep(animated, sleeping)
	end

	local name: string = choose(state)
	local track: AnimationTrack = animated.tracks[name]
	animated.speed = speed or AUTHORED
	animated.wanted = false

	local playing: AnimationTrack? = animated.playing
	if track ~= playing then
		if playing and animated.waits and not animated.granted then
			animated.wanted = true
		else
			if playing then
				playing:Stop()
			end

			-- Play starts a track at its authored speed
			track:Play()
			animated.playing = track
			animated.rate = AUTHORED
		end
	end
	animated.granted = false
	animated.pace = step and Pace(state, name, step) or AUTHORED

	-- A climb holds still while the climber does, read off the track playing, which a waiting switch leaves as it was
	animated.still = animated.playing == animated.tracks.climb and state.velocity == vector.zero
	run(animated)

	local lands: number = state.lands
	local land: AnimationTrack = animated.land
	if not STILL[name] then
		if land.IsPlaying then
			land:Stop()
		end
	elseif animated.lands ~= nil and lands ~= animated.lands and full then
		land:Play()

		if animated.speed ~= AUTHORED then
			land:AdjustSpeed(animated.speed)
		end
	end
	animated.lands = lands
end

--[[
    Sets the pool's track speed on a rig at once, its playing track and a
    landing playing over it, so a speed of 0 holds the rig still where it
    is until the speed changes, and a climb held still stays still
--]]

function Animate.speed(animated: Animated, speed: number)
	Turns.speed(animated.steps, speed)
	animated.speed = speed
	run(animated)

	local land: AnimationTrack = animated.land
	if land.IsPlaying then
		land:AdjustSpeed(speed)
	end
end

--[[
    Stops every track at once and lets the feet go, for a rig that leaves
    Workspace, goes back to the pool or ragdolls. The next pose plays from
    the start and plays no landing for the land it missed
--]]

function Animate.stop(animated: Animated)
	sleep(animated, false)
	local steps: Turns.Run? = animated.steps
	if steps then
		Turns.cancel(steps)
		steps.overflow = 0
	end

	local playing: AnimationTrack? = animated.playing
	if playing then
		playing:Stop(INSTANT)
		animated.playing = nil
	end

	animated.land:Stop(INSTANT)
	animated.lands = nil
	animated.planted = false
end

--[[
    Connects each named marker of one state's track to the rig's fire,
    once per state
--]]

function Animate.watch(animated: Animated, state: string, names: { string })
	local track: AnimationTrack? = animated.tracks[state]
	if not track or animated.watched[state] then
		return
	end

	animated.watched[state] = true

	local fire: Fire = animated.fire
	for _, name: string in names do
		local connection: RBXScriptConnection = track:GetMarkerReachedSignal(name):Connect(function (value: string)
			fire(name, value)
		end)

		table.insert(animated.connections, connection)
	end
end

--[[
    The names of every marker an animation's clip holds, a KeyframeSequence's
    KeyframeMarkers and a CurveAnimation's MarkerCurves alike. It yields
    while the engine reads the clip, and errors when it can't
--]]

function Animate.markers(animation: Animation): { string }
	local clip: AnimationClip = AnimationClipProvider:GetAnimationClipAsync(animation.AnimationId)

	local names: { string } = {}
	for _, item: Instance in clip:GetDescendants() do
		local marker: boolean = item:IsA("KeyframeMarker") or item:IsA("MarkerCurve")
		if marker and not table.find(names, item.Name) then
			table.insert(names, item.Name)
		end
	end

	return names
end

--[[
    Disconnects every marker connection and lets the feet go, for a rig
    that ragdolls or is destroyed
--]]

function Animate.release(animated: Animated)
	local steps: Turns.Run? = animated.steps
	if steps then
		Turns.release(steps)
		animated.steps = nil
	end

	for _, connection: RBXScriptConnection in animated.connections do
		connection:Disconnect()
	end
	table.clear(animated.connections)

	animated.planted = false
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Bend, _: Types.Stance = Animate, Bend, Stance
local _: typeof(Animate), _: typeof(Bend), _: typeof(Stance) =
	Animate :: Types.Own, Bend :: Types.Bend, Stance :: Types.Stance

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Animate, { Bend, Stance }, "Animate")

return Animate :: Types.Animate
