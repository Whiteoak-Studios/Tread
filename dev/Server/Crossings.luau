--[[
    The gap check's crossings: the target's steer, the client's line heard,
    each crossing ended and printed, how still the viewer held, and the tally
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Gap = require(ServerScriptService.Server.Gap)
local GapLine = require(ReplicatedStorage.Shared.Dev.GapLine)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Reveals = require(ServerScriptService.Server.Reveals)

local CROSSINGS: number = require(ServerScriptService.Server.Config.GapCrossing).crossings
local STILL: number = require(ServerScriptService.Server.Config.GapCrossing).still
local WAIT: number = require(ServerScriptService.Server.Config.GapCrossing).wait
local LEVEL: number = 1e-6 -- Below this a look flattened onto the ground has no direction
local LENIENT: string = "lenient" -- G8's reading that counts a stretch longer than the grace
local FIGURE: string = "%.3f" -- Studs and degrees, as the lines print them

-- How the target is steered: at rest until it goes, then along the path, turning at each end
export type Motion = {
	going: boolean,
	direction: number, -- 1 along +Z, -1 along -Z
	turns: number, -- Ends it has turned at since it went
	near: number, -- The Z of the path's -Z end
	far: number, -- And of its +Z end
}

-- What the bot harness's runs call around a window, which the client's lines open and close
type Probe = {
	start: (entries: { any }) -> (),
	stop: (samples: { [string]: { number } }) -> string,
}

-- The part of the client lines' window a crossing hears the client's line from
type Window = {
	lines: { [Player]: string }, -- Each real player's line, as their report gave it
}

-- What every pass reads, from the check's start to its clean-up
export type Context = {
	server: Tread.Server,
	player: Player,
	character: Tread.Character,
	layout: Gap.Layout,
	blocked: Reveals.Blocked,
	window: Window,
	probe: Probe,
	sprint: number, -- Studs a second the target sprints at
	rate: number, -- Relay ticks a second
	nearRadius: number, -- Anti-ESP's, inside which a pass is near
	cone: number?, -- The out-of-view cone's degrees either side of the look, nil while it is off
	pastOn: boolean, -- Whether the relay carries a past with a reveal
}

local Crossings = {}

-- Degrees a look turns from a level way across the ground, 0 for a look straight up or down
function Crossings.lookOff(look: Vector3, toward: Vector3): number
	local flat: Vector3 = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < LEVEL then
		return 0
	end

	return math.deg(math.acos(math.clamp(flat.Unit:Dot(toward), -1, 1)))
end

--[[
    The target's program: at rest until it goes, then a sprint along the
    path with its yaw held, turning at each end until it has made every
    crossing, then at rest again
--]]

function Crossings.steer(motion: Motion): Programs.Steer
	return function (command: Tread.Command, _: number, position: vector)
		if not motion.going then
			return
		end

		local past: boolean = (motion.direction > 0 and position.z >= motion.far)
			or (motion.direction < 0 and position.z <= motion.near)
		if past then
			motion.turns += 1
			motion.direction = -motion.direction

			if motion.turns >= CROSSINGS then
				motion.going = false
				return
			end
		end

		-- The step's yaw 0 looks along -Z, so a half turn looks along +Z
		command.yaw = motion.direction > 0 and math.pi or 0
		command.forward = 1
		command.sprint = true
	end
end

--[[
    Whether the server's exact tests from an eye find a standing body like
    the one given hidden on both sets, set at a place on the floor
--]]

local function hiddenFrom(
	eye: Vector3,
	like: Tread.State,
	floor: number,
	blocked: Reveals.Blocked
): (place: GapLine.Place) -> boolean
	local body: Reveals.Sighting = Reveals.sighting("body")
	local hull: Reveals.Sighting = Reveals.sighting("hull")
	local size: Vector3 = like.standingBox.size

	return function (place: GapLine.Place): boolean
		local feet: Vector3 = Vector3.new(place.x, floor, place.z)
		local middle: Vector3 = feet + Vector3.new(0, size.Y / 2, 0)

		local state: Tread.State = table.clone(like)
		state.root = feet
		state.velocity = Vector3.zero
		state.hullCenter = middle
		state.standingBox = { cframe = CFrame.new(middle), size = size }
		Reveals.sight(body, hull, eye, state, blocked)

		return not body.visible and not hull.visible
	end
end

-- Takes the client's line for a crossing's window, or why there is none
function Crossings.hear(crossing: Gap.Crossing, context: Context)
	local line: string? = context.window.lines[context.player]
	if not line then
		crossing.missing = `{context.player.Name} sent no line within {WAIT} s`
		return
	end

	local capture: GapLine.Capture? = GapLine.decode(line)
	if not capture then
		crossing.missing = "its line held no frames the check could read"
		return
	end

	crossing.client = capture
end

--[[
    Ends a crossing: G8's episodes counted, the client's frames judged
    against each set's open ticks, the body set's it drew no frame in named,
    the frozen rig's jump tested from the viewer's eye on a body like the
    target's, and its line printed
--]]

function Crossings.finish(
	crossing: Gap.Crossing,
	context: Context,
	episodes: { Reveals.Episode },
	target: Tread.Character
)
	for _, episode: Reveals.Episode in episodes do
		if episode.reading == LENIENT then
			crossing.lenient += 1
		else
			crossing.strict += 1
		end
	end

	local capture: GapLine.Capture? = crossing.client
	if capture then
		local late: number, drawnAt: number? = Gap.judge(capture.frames, capture.arrival, crossing.bodyOpen)
		local hullLate: number = Gap.judge(capture.frames, capture.arrival, crossing.open)
		local eye: Vector3 = context.character:getState().eye
		local hidden: (place: GapLine.Place) -> boolean =
			hiddenFrom(eye, target:getState(), context.layout.center.Y, context.blocked)

		crossing.late = late
		crossing.hullLate = hullLate
		crossing.unwatched = Gap.unwatched(capture.frames, crossing.bodyTicks)
		crossing.drawnAt = drawnAt
		crossing.jump = Gap.behind(capture.frozen, capture.thawed, hidden)
	end

	print(Gap.line(crossing, context.rate, context.pastOn))
end

--[[
    Prints how far the viewer moved and looked off the walls over a pass,
    and adds a problem for each past what a pass allows
--]]

function Crossings.steady(context: Context, at: Gap.Pass, moved: number, turned: number, problems: { string })
	local player: Player = context.player
	local movedText: string = string.format(FIGURE, moved)
	local turnedText: string = string.format(FIGURE, turned)
	print(`GapCrossing {at.name}: the viewer moved {movedText} studs at most and looked {turnedText}° off the walls`)

	if moved > STILL then
		table.insert(problems, `{at.name}: {player.Name} moved {movedText} studs, past the {STILL} a pass allows`)
	end

	local cone: number? = context.cone
	if cone ~= nil and turned > cone then
		local rate: string = "so the target's records came at the out-of-view rate"
		table.insert(
			problems,
			`{at.name}: {player.Name} looked {turnedText}° off the walls, past the {cone}° cone, {rate}`
		)
	end
end

--[[
    The line that sums every pass's crossings. A crossing whose client drew
    no frame in some of the body set's open ticks adds a problem, since
    those ticks can't be judged
--]]

function Crossings.tally(all: { Gap.Crossing }, context: Context, problems: { string }): string
	local late: number = 0
	local unwatched: number = 0
	local atArrival: number = 0
	local behind: number = 0
	local carried: number = 0
	for _, crossing: Gap.Crossing in all do
		late += crossing.late or 0

		local ticks: { number }? = crossing.unwatched
		if ticks and #ticks > 0 then
			unwatched += #ticks

			local where: string = `{crossing.pass} crossing {crossing.index}`
			local drew: string = `the client drew no frame in {#ticks} of the body set's open ticks ({Gap.list(ticks)})`
			table.insert(problems, `{where}: {drew}, so the check can't say whether the rig was drawn in them`)
		end

		local capture: GapLine.Capture? = crossing.client
		if capture and capture.arrival ~= nil and crossing.drawnAt == capture.arrival then
			atArrival += 1
		end

		if crossing.jump == true then
			behind += 1
		end

		local past: { number }? = crossing.past
		if past and #past > 0 then
			carried += 1
		end
	end

	local relay: string = context.pastOn and "on" or "off"
	local bodySet: string = `{late} late frames by the body set, {unwatched} of its open ticks unwatched`
	local counts: string = `{bodySet}, {atArrival} drawn at the reveal's arrival frame`
	local rest: string = `{behind} jumps behind the walls, {carried} reveals with a past, relay.past {relay}`

	return `{#all} crossings over {#context.layout.passes} passes: {counts}, {rest}`
end

return Crossings
