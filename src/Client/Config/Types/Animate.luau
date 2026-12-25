--[[
    Animate's types: a drawn rig's tracks, layer and legs, and its members,
    the functions each of its files defines, one part per file, and their
    join
--]]

--!strict
--!native
local State = require(script.Parent.Parent.Parent.Parent.Step.State)
local Turns = require(script.Parent.Parent.Parent.Rigs.Turns)

type Collision = State.Collision
type Settings = State.Settings
type State = State.State

export type Animations = { [string]: Animation }

-- What a marker one of the rig's tracks reaches calls, with the marker's name and value
export type Fire = (marker: string, value: string) -> ()

-- A rotation by the directions it turns the X, Y and Z axes to, and a place
export type Frame = {
	x: vector,
	y: vector,
	z: vector,
	p: vector,
}

-- How one leg of the template bends, which every rig built from it shares, all in its root's space
export type Place = {
	hip: string, -- The leg's logical joints
	knee: string,
	ankle: string,
	foot: Vector3, -- The foot's center, which its ray is cast under
	rest: vector, -- The ankle's pivot at rest, which a planted target raises or lowers
	line: vector, -- The way from the hip's pivot to the ankle's at rest
	upper: number, -- The bones' lengths, pivot to pivot
	lower: number,
	base: Frame, -- The Root's C0, the hips' frame before their pose
	mount: Frame, -- The hip's C0 in the space the Root's pose turns
	hipInThigh: Frame, -- The hip's rest axes in the rest thigh's bend axes
	thighInKnee: Frame, -- The rest thigh's bend axes in the knee's rest axes
	kneeInShin: Frame, -- The knee's rest axes in the rest shin's bend axes
	shinInAnkle: Frame, -- The rest shin's bend axes in the ankle's rest axes
	ankleAxes: Frame, -- The ankle's rest axes
}

-- One rig's leg: its own joints, and where its ankle goes while its foot is planted
export type Leg = {
	place: Place,
	hip: AnimationConstraint,
	knee: AnimationConstraint,
	ankle: AnimationConstraint,
	target: vector, -- Where the ankle's pivot goes, in the root's space
	planted: boolean, -- Whether its ray found ground that needs a bend
	weight: number, -- Progress from the authored pose to a planted one
	from: number, -- Ankle height when the last change of target began
	goal: number, -- New ankle height
	travel: number, -- Progress between the two heights
}

export type Animated = {
	animator: Animator,
	tracks: { [string]: AnimationTrack }, -- One per state, by the state's name
	steps: Turns.Run?, -- The pair loaded for idle turns, if configured and available
	checkedSteps: boolean?, -- Once per Animator, including a load that failed
	downLoop: boolean?, -- The old loop flag while a sleeper plays the downed clip
	playing: AnimationTrack?, -- The locomotion track now playing
	waits: boolean, -- Whether a switch from one track to another waits for its pool to grant it
	granted: boolean, -- Whether the next pose may switch, as its pool granted
	wanted: boolean, -- Whether the last pose kept the track playing while it waited to switch
	speed: number, -- The pool's track speed, a share of each track's authored speed
	pace: number, -- The picked track's share of that speed, a gait's its body's speed over its stance's, else 1
	rate: number, -- The speed the playing track was last given
	still: boolean, -- Whether the playing track holds its pose, as a climb does while the climber is still
	land: AnimationTrack,
	lands: number?, -- The land counter the last pose saw, nil before the first
	waist: AnimationConstraint, -- The joint the aim and lean layer turns
	neck: AnimationConstraint, -- The joint the head offset turns, on top of the aim
	root: AnimationConstraint, -- The joint the legs hang from, whose pose they read at each step
	pitch: number, -- Radians
	yaw: number, -- Radians off the facing, a recoil kick's
	lean: number, -- Degrees
	tilt: CFrame, -- The layer the three make
	tilted: boolean, -- Whether the layer turns anything
	headYaw: number, -- The head offset, radians
	headPitch: number,
	turn: CFrame, -- The neck's layer the head offset makes
	turned: boolean, -- Whether it turns anything
	detailed: boolean, -- Whether the Animator is asked to evaluate at full fidelity
	planted: boolean, -- Whether the foot rays are cached for this pose
	idleFeet: number?, -- Seconds to ease idle corrections, nil to plant every contact
	level: boolean?, -- The clip alone places the feet, with no bend left to fade out
	legs: { Leg },
	connections: { RBXScriptConnection }, -- The marker connections, which release disconnects
	watched: { [string]: boolean }, -- The states whose markers are connected
	fire: Fire,
}

export type Own = {
	check: (animations: Animations) -> (),
	load: (
		rig: Model,
		joints: { [string]: AnimationConstraint },
		animations: Animations,
		places: { Place },
		fire: Fire
	) -> Animated,
	choose: (state: State) -> string,
	pose: (animated: Animated, state: State, full: boolean, speed: number?, step: Settings?, sleeping: boolean?) -> (),
	speed: (animated: Animated, speed: number) -> (),
	stop: (animated: Animated) -> (),
	watch: (animated: Animated, state: string, names: { string }) -> (),
	markers: (animation: Animation) -> { string },
	release: (animated: Animated) -> (),
}

export type Bend = {
	places: (root: BasePart, joints: { [string]: AnimationConstraint }) -> { Place },
	layer: (animated: Animated, dt: number?) -> (),
}

export type Stance = {
	legs: (joints: { [string]: AnimationConstraint }, places: { Place }) -> { Leg },
	detail: (animated: Animated, full: boolean) -> (),
	aim: (animated: Animated, pitch: number, lean: number, yaw: number, headYaw: number, headPitch: number) -> (),
	plant: (
		animated: Animated,
		frame: CFrame,
		feet: number,
		reach: number,
		collision: Collision,
		planting: boolean,
		moved: boolean
	) -> (),
}

export type Animate = {
	check: index<Own, "check">,
	load: index<Own, "load">,
	choose: index<Own, "choose">,
	pose: index<Own, "pose">,
	speed: index<Own, "speed">,
	stop: index<Own, "stop">,
	watch: index<Own, "watch">,
	markers: index<Own, "markers">,
	release: index<Own, "release">,
	places: index<Bend, "places">,
	layer: index<Bend, "layer">,
	legs: index<Stance, "legs">,
	detail: index<Stance, "detail">,
	aim: index<Stance, "aim">,
	plant: index<Stance, "plant">,
}

return {}
