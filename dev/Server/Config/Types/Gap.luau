--[[
    The gap check's layout, the tick the server saw and a crossing, and the
    functions each of its files defines, one part per file, with their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GapLine = require(ReplicatedStorage.Shared.Dev.GapLine)

type Capture = GapLine.Capture
type Frame = GapLine.Frame
type Place = GapLine.Place

export type Config = typeof(require(ServerScriptService.Server.Config.GapCrossing))

-- A block's place and size, centered
export type Part = {
	center: Vector3,
	size: Vector3,
}

-- One viewer spot and the path behind the walls a target sprints along from it
export type Pass = {
	name: string, -- How its lines name it, by the viewer's studs from the wall line and the path's behind it
	spot: Vector3, -- The viewer's feet on the floor's top
	look: Vector3, -- The way the viewer is set down looking, level and toward the walls
	path: number, -- The X the target sprints along
	reach: number, -- Studs either way of the gap's Z the path runs
	distance: number, -- Studs from the viewer's feet to the path
	shadow: number, -- Studs either way of the gap's Z the walls hide the path from the viewer's feet
}

export type Layout = {
	center: Vector3, -- The gap's middle on the floor's top
	floor: Part,
	walls: { Part }, -- The visible walls, the -Z one first
	occluders: { Part }, -- Each wall's occluder-only part, in the same order
	passes: { Pass },
}

-- What the server saw of the target on one relay tick, which the check refills each tick
export type Seen = {
	tick: number, -- The relay tick, as the server counts it
	zone: boolean, -- Whether the target stood within the zone either way of the gap
	hull: boolean, -- Whether the hull set's exact test found it visible
	body: boolean, -- Whether the body set's did
	reason: string, -- Anti-ESP's reason for the pair, as the relay asked
	revealed: { number }?, -- The past ages of a reveal of the target the tick's blocks carried, nil for none
	hid: boolean, -- Whether they carried a hide of it
}

-- One crossing of the path, from the server's ticks and, once its line comes, the client's frames
export type Crossing = {
	pass: string,
	kind: string, -- near or far, by anti-ESP's near radius
	index: number, -- Which of the pass's crossings, from 1
	direction: number, -- 1 for one along +Z, -1 along -Z
	open: { [number]: boolean }, -- The hull set's open ticks in the zone, by their low 16 bits
	bodyOpen: { [number]: boolean }, -- And the body set's
	bodyTicks: { number }, -- The body set's open ticks in the zone again, as the server counts them, in order
	entered: number?, -- The first tick in the zone the hull set found the target visible
	bodyEntered: number?,
	closed: number?, -- The first one in the zone after that it didn't
	bodyClosed: number?,
	last: string, -- Anti-ESP's reason on the tick before
	found: number?, -- The first tick in the zone anti-ESP's reason turned Clear
	rode: number?, -- The first tick in the zone whose blocks carried the target's reveal
	past: { number }?, -- That reveal's past ages, oldest first
	lastClear: number?, -- The last tick since found the reason was Clear, before the hide rode
	hideRode: number?, -- The first tick after closed whose blocks carried the target's hide
	lenient: number, -- G8's body-set episodes over the crossing, under each reading
	strict: number,
	client: Capture?, -- The client's frames, nil until its line came
	missing: string?, -- Why the client's part is missing, nil while it isn't
	late: number?, -- The client's frames in the body set's open ticks with the rig undrawn
	hullLate: number?, -- And in the hull set's
	unwatched: { number }?, -- The body set's open ticks the client drew no frame in, nil until its frames are judged
	drawnAt: number?, -- The first frame from the arrival on with the rig drawn
	jump: boolean?, -- Whether the frozen rig's place and its thawed place were both hidden by the walls
}

export type Own = {
	layout: (config: Config) -> Layout,
	wire: (tick: number) -> number,
	crossing: (pass: string, kind: string, index: number, direction: number) -> Crossing,
	carried: (frame: { [string]: any }, slot: number, generation: number) -> ({ number }?, boolean),
	track: (crossing: Crossing, seen: Seen) -> (),
	judge: (frames: { Frame }, arrival: number?, open: { [number]: boolean }) -> (number, number?),
	unwatched: (frames: { Frame }, ticks: { number }) -> { number },
	behind: (frozen: Place?, thawed: Place?, hidden: (place: Place) -> boolean) -> boolean,
}

export type Text = {
	list: (values: { number }) -> string,
	line: (crossing: Crossing, rate: number, pastOn: boolean) -> string,
}

export type Gap = {
	layout: index<Own, "layout">,
	wire: index<Own, "wire">,
	crossing: index<Own, "crossing">,
	carried: index<Own, "carried">,
	track: index<Own, "track">,
	judge: index<Own, "judge">,
	unwatched: index<Own, "unwatched">,
	behind: index<Own, "behind">,
	list: index<Text, "list">,
	line: index<Text, "line">,
}

return {}
