--[[
    The GapCrossing check's pure parts: the floor, walls and passes laid out
    from its config, each crossing's ticks as the server saw them, the judge
    of the client's frames, and the line each crossing prints
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Merge = require(Packages.Tread.Functions.Merge)

local GapLine = require(ReplicatedStorage.Shared.Dev.GapLine)
local Text = require(script.Text)
local Types = require(ServerScriptService.Server.Config.Types.Gap)

local WRAP: number = 2 ^ 16 -- A block's relay tick is a u16, so a render tick meets the server's by its low 16 bits
local CLEAR: string = "Clear" -- Anti-ESP's reason for a pair whose last test found a ray open
local SIDES: { number } = { -1, 1 } -- The walls either way of the gap along Z, the -Z one first
local ACROSS: Vector3 = Vector3.new(1, 0, 0) -- From each viewer toward the walls, the way it is set down looking

type Config = Types.Config
type Frame = GapLine.Frame
type Place = GapLine.Place

-- The types callers name through the gap check, which its types file holds
export type Part = Types.Part
export type Pass = Types.Pass
export type Layout = Types.Layout
export type Seen = Types.Seen
export type Crossing = Types.Crossing

local Gap = {}

--[[
    Lays the check out from its config: the floor under every spot and
    path with its margin, two walls in line along Z either side of the gap
    with each occluder inset inside on its sides and top and standing on
    the floor's top, and each pass's viewer spot out along -X and path
    behind the walls along +X, with the walls' shadow on it
--]]

function Gap.layout(config: Config): Layout
	local center: Vector3 = config.center
	local wall: index<Config, "wall"> = config.wall
	local size: Vector3 = Vector3.new(wall.width, wall.height, wall.length)
	local middle: number = config.gap / 2 + wall.length / 2 -- Each wall's middle from the gap's
	local ends: number = config.gap / 2 + wall.length -- Each wall's far end from the gap's middle

	-- The floor is outside anti-ESP's include list, so an occluder lifted off it leaves a slit rays pass under
	local inset: number = wall.inset
	local shrink: Vector3 = Vector3.new(2 * inset, inset, 2 * inset)
	local lower: Vector3 = Vector3.new(0, inset / 2, 0)

	local walls: { Part } = {}
	local occluders: { Part } = {}
	for _, side: number in SIDES do
		local at: Vector3 = center + Vector3.new(0, wall.height / 2, side * middle)
		table.insert(walls, { center = at, size = size })
		table.insert(occluders, { center = at - lower, size = size - shrink })
	end

	local passes: { Pass } = {}
	local farthest: number = 0
	local deepest: number = 0
	local longest: number = 0
	for _, pass: { viewer: number, behind: number, reach: number } in config.passes do
		local distance: number = pass.viewer + pass.behind
		table.insert(passes, {
			name = `viewer {pass.viewer} path {pass.behind}`,
			spot = center - Vector3.new(pass.viewer, 0, 0),
			look = ACROSS,
			path = center.X + pass.behind,
			reach = pass.reach,
			distance = distance,
			shadow = ends * distance / pass.viewer,
		})

		farthest = math.max(farthest, pass.viewer)
		deepest = math.max(deepest, pass.behind)
		longest = math.max(longest, pass.reach)
	end

	local margin: number = config.margin
	local thickness: number = config.thickness
	local floor: Part = {
		center = center + Vector3.new((deepest - farthest) / 2, -thickness / 2, 0),
		size = Vector3.new(farthest + deepest + 2 * margin, thickness, 2 * (longest + margin)),
	}

	return { center = center, floor = floor, walls = walls, occluders = occluders, passes = passes }
end

-- A relay tick, or a render time's whole tick, by the low 16 bits a block carries
local function wire(tick: number): number
	return math.floor(tick) % WRAP
end

Gap.wire = wire

-- A crossing before its first tick
function Gap.crossing(pass: string, kind: string, index: number, direction: number): Crossing
	return {
		pass = pass,
		kind = kind,
		index = index,
		direction = direction,
		open = {},
		bodyOpen = {},
		bodyTicks = {},
		entered = nil,
		bodyEntered = nil,
		closed = nil,
		bodyClosed = nil,
		last = "",
		found = nil,
		rode = nil,
		past = nil,
		lastClear = nil,
		hideRode = nil,
		lenient = 0,
		strict = 0,
		client = nil,
		missing = nil,
		late = nil,
		hullLate = nil,
		unwatched = nil,
		drawnAt = nil,
		jump = nil,
	}
end

--[[
    What one tick's tap frame, decoded, carried for a slot's life: the past
    ages of its reveal, nil for no reveal, and whether it carried its hide
--]]

function Gap.carried(frame: { [string]: any }, slot: number, generation: number): ({ number }?, boolean)
	local revealed: { number }? = nil
	local hid: boolean = false

	for _, block: { [string]: any } in frame.blocks do
		for _, reveal: { [string]: any } in block.reveals do
			if reveal.slot == slot and reveal.generation == generation then
				local ages: { number } = {}
				for _, entry: { [string]: any } in reveal.past do
					table.insert(ages, entry.age)
				end

				revealed = ages
			end
		end

		for _, hide: { [string]: any } in block.hides do
			if hide.slot == slot and hide.generation == generation then
				hid = true
			end
		end
	end

	return revealed, hid
end

--[[
    Counts one tick into a crossing. In the zone, each set's open ticks,
    its first open one and the first closed one after it, the tick anti-ESP
    turned Clear and the first tick a reveal rode. From found on, the last
    Clear tick, until the first hide after the ray closed rides
--]]

function Gap.track(crossing: Crossing, seen: Seen)
	local tick: number = seen.tick

	if seen.zone then
		if seen.hull then
			crossing.open[wire(tick)] = true
			crossing.entered = crossing.entered or tick
		elseif crossing.entered ~= nil and crossing.closed == nil then
			crossing.closed = tick
		end

		if seen.body then
			crossing.bodyOpen[wire(tick)] = true
			table.insert(crossing.bodyTicks, tick)
			crossing.bodyEntered = crossing.bodyEntered or tick
		elseif crossing.bodyEntered ~= nil and crossing.bodyClosed == nil then
			crossing.bodyClosed = tick
		end

		if seen.reason == CLEAR and crossing.last ~= CLEAR and crossing.found == nil then
			crossing.found = tick
		end

		local revealed: { number }? = seen.revealed
		if revealed and crossing.rode == nil then
			crossing.rode = tick
			crossing.past = revealed
		end
	end

	if crossing.found ~= nil and crossing.hideRode == nil then
		if seen.reason == CLEAR then
			crossing.lastClear = tick
		end

		if seen.hid and crossing.closed ~= nil then
			crossing.hideRode = tick
		end
	end

	crossing.last = seen.reason
end

--[[
    Judges the client's frames: the frames late, each whose render time
    fell in an open tick while the rig was undrawn, and the first frame from
    the reveal's arrival on that drew the rig, nil with no arrival or none
--]]

function Gap.judge(frames: { Frame }, arrival: number?, open: { [number]: boolean }): (number, number?)
	local late: number = 0
	for _, frame: Frame in frames do
		if not frame.drawn and open[wire(frame.render)] then
			late += 1
		end
	end

	if arrival == nil then
		return late, nil
	end

	for index: number = arrival, #frames do
		if frames[index].drawn then
			return late, index
		end
	end

	return late, nil
end

--[[
    The ticks given that the client drew no frame in, in their order, a
    frame's render time meeting a tick by the low 16 bits a block carries,
    as the judge meets them
--]]

function Gap.unwatched(frames: { Frame }, ticks: { number }): { number }
	local watched: { [number]: boolean } = {}
	for _, frame: Frame in frames do
		watched[wire(frame.render)] = true
	end

	local unwatched: { number } = {}
	for _, tick: number in ticks do
		if not watched[wire(tick)] then
			table.insert(unwatched, tick)
		end
	end

	return unwatched
end

-- Whether the frozen rig's jump stayed behind the walls: both its places known, and the server's test hides each
function Gap.behind(frozen: Place?, thawed: Place?, hidden: (place: Place) -> boolean): boolean
	if frozen == nil or thawed == nil then
		return false
	end

	return hidden(frozen) and hidden(thawed)
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Text = Gap, Text
local _: typeof(Gap), _: typeof(Text) = Gap :: Types.Own, Text :: Types.Text

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Gap, { Text }, "Gap")

return Gap :: Types.Gap
