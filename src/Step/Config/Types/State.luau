--[[
    The shared table's types the step reads: the game's field declarations,
    its collision functions and water, and the step block's settings
--]]

--!strict
--!native
-- One declaration of the game's, as the shared table's fields lists give it
export type Field = {
	name: string,
	type: "uint" | "int" | "bool" | "group",
	bits: number?, -- A number's width, at most 32
	min: number?, -- A number's range inside its width
	max: number?,
	count: number?, -- A list of at most this many, its length packed in front
	kind: ("held" | "carried" | "dropped")?, -- Required on a command field
	start: (number | boolean)?, -- A rule-state or server-set field's value when a character is built
	fields: { Field }?, -- A group's own fields
	optional: boolean?, -- A slot-table or held-item field packed behind a presence bit
}

export type Fields = {
	command: { Field }, -- Each Move command's fields
	rules: { Field }, -- The rule-state block
	server: { Field }, -- The server-set block
	slot: { Field }, -- The slot-table fields, a character's look
	held: { Field }, -- The held-item fields
}

-- A hit as a game's own collision functions give it, on Vector3
export type GameHit = {
	distance: number, -- Studs along the cast's direction before it met the surface, as RaycastResult.Distance
	position: Vector3,
	normal: Vector3,
	material: Enum.Material,
	instance: Instance?,
}

-- The shared table's collision key: a game's own four functions, or none of them and the instances engine casts may
-- hit. Beside its own functions, include narrows the overlap probe to those parts, which otherwise tests every part
-- with CanCollide on. Tread only reads each key
export type GameCollision = {
	read ray: ((origin: Vector3, direction: Vector3) -> GameHit?)?,
	read sweep: ((center: Vector3, size: Vector3, direction: Vector3) -> GameHit?)?,
	read rest: ((center: Vector3, size: Vector3) -> number?)?,
	read sphere: ((center: Vector3, radius: number, direction: Vector3) -> GameHit?)?,
	read include: { Instance }?,
}

-- The water surface's height at a point, or nil for none
export type Water = (x: number, z: number) -> number?

export type LyingBox = {
	length: number,
	width: number,
	height: number,
	lift: number, -- How far above the ground its center sits
}

-- The crouch slide, which runs only for a game whose step block gives it
export type Slide = {
	start: number, -- The horizontal speed a slide needs to start, studs/s
	boost: number, -- The studs/s it adds at the start, never past the sprint plus the boost
	friction: number, -- The studs/s it loses each second
	slope: number, -- The share of gravity along the ground that speeds it downhill and slows it uphill, 0 to 1
	read maxSlope: number?, -- Degrees above level a slide accepts, up to the walkable limit
	max: number, -- Its top speed
	stop: number, -- Minimum horizontal speed to continue, below start
	steer: number, -- Degrees a second its direction turns toward the move input
	read hold: number?, -- Seconds crouch must stay held after a qualifying sprint, 0.2 when omitted
	read momentum: number?, -- Seconds of uninterrupted moving sprint before the press, 0.5 when omitted
	read cooldown: number?, -- Deprecated. Accepted for old step tables and ignored
}

-- The shared table's step block, every key a game gives
export type Settings = {
	gravity: number, -- Studs/s²
	walk: number, -- The stance speeds, studs/s
	sprint: number,
	read sprintRamp: number?, -- Seconds to reach sprint speed from a walk, 0.5 when omitted and instant at 0
	read sprintForwardOnly: boolean?, -- Require positive forward input on the ground and in the air
	crouch: number,
	swim: number,
	swimSprint: number,
	ladder: number,
	ladderSprint: number,
	jump: number, -- A jump's upward speed
	stepHeight: number,
	walkable: number, -- The lowest ground normal Y a body walks on
	standable: number, -- The lowest it stands on without gaining height
	terminal: number, -- The terminal falling speed
	landing: number, -- Seconds in the air before a landing counts
	airEase: number, -- How fast velocity moves toward the target, per second
	ladderEase: number,
	waterEase: number,
	waterEntry: number, -- The share of velocity kept on entering water
	radius: number, -- The hull's half width
	standing: number, -- The hull's heights
	crouched: number,
	eyeStanding: number, -- The eye heights above the feet
	eyeCrouched: number,
	eyeDowned: number,
	eyeEase: number,
	clearance: number, -- The eye's distance from walls and ceilings
	clearanceStart: number, -- How far below the hull's top the clearance cast starts
	lean: number, -- The lean limit, degrees
	leanRate: number, -- The fastest lean the server accepts
	headCone: number, -- The head offset's cone around facing, degrees
	ladderDrop: number, -- Degrees below level past which a climb loses its up part and a grounded body never mounts
	swimEnter: number,
	swimLeave: number,
	floatDepth: number, -- An idle swimmer's feet below the surface
	crouchDepth: number, -- The depth past which crouch is refused
	mantleHeight: number, -- The mantle's reach above the last ground
	mantleReach: number, -- How far past the hull's front a ledge's face may stand for a mantle
	mantleTime: number,
	mantleArc: number, -- How far the mantle's path arches over the point where its feet clear the top
	read mantleExclude: { Instance }?, -- The roots whose surfaces and descendants can't be mantled
	ladderJump: number,
	headSlide: number, -- How fast a character slides off another's head
	lyingBox: LyingBox,
	read slide: Slide?, -- With none, nothing slides. Read only, so a step table from a game's own module fits with it
}

return {}
