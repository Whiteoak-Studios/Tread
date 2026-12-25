--[[
    The doorway and window check: a target bot just inside each marker and
    a viewer bot out along its opening's axis, watched in batches on laid
    platforms, a marker failing when its target is seen while unsent
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Engine = require(Packages.Tread.Step.Engine)

-- Requiring each finds the module the running server started: anti-ESP's verdicts each pair's fail-opens are read
-- from, and the relay whose workers the check's views go on
local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Relay = require(Packages.Tread.Server.Relay)

local Common = require(script.Parent.Common)
local Content = require(script.Parent.Content)
local Episodes = require(script.Parent.Episodes)
local Hold = require(script.Parent.Hold)
local LifeOf = require(ServerScriptService.Server.Functions.LifeOf)
local Look = require(script.Parent.Look)
local Markers = require(script.Parent.Markers)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local OpeningsConfig = require(ServerScriptService.Server.Config.Reveals).openings

local BATCH: number = OpeningsConfig.batch
local SETTLE: number = OpeningsConfig.settle
local HOLD: number = OpeningsConfig.hold
local PROBE: number = OpeningsConfig.probe
local VIEW: number = OpeningsConfig.view
local MARGIN: number = OpeningsConfig.margin
local INSIDE: number = OpeningsConfig.inside
local LIFT: number = OpeningsConfig.lift
local VERSION: number = Tread.CODEC_VERSION
local SEED: number = 1 -- An idle bot draws nothing, so its seed never matters
local FOLDER: string = "Openings" -- The folder the check lays its platforms in
local OPENINGS_GROUP: string = "openings" -- What the fleet's entries call the check's bots
local LABEL: string = "Openings" -- What the check's lines are headed with
local ON_WORKERS: boolean = true -- The check's bots' views go on the relay's workers, where the server started some
local SEPARATOR: string = Common.SEPARATOR
local BODY_SET: string = Common.BODY_SET
local HULL_SET: string = Common.HULL_SET

type Blocked = Types.Blocked
type Held = Types.Held
type Key = Types.Key
type Placement = RevealShapes.Placement
type Sighting = RevealShapes.Sighting
type Sizes = RevealShapes.Sizes

-- One opening's pair in the doorway and window check
type Opening = {
	marker: BasePart,
	placement: Placement,
	target: Tread.Character?,
	viewer: Tread.Character?,
	key: Key?,
	held: Held,
	stop: (() -> ())?,
	seen: boolean, -- Whether the body set ever found its target visible
	failed: boolean, -- Whether it ever did while the viewer wasn't sent it
	hullFailed: boolean, -- Whether the hull set ever did
	failOpens: number, -- Ticks the pair was sent by failing open
}

local Openings = {}

--[[
    The doorway and window check: a target bot just inside each marker and
    a viewer bot out along its opening's axis, both idle on laid platforms,
    in batches, each viewer's sink connected as it is built, and every
    bot's view on the relay's workers where the server started some, its
    mode line printed once the first batch has settled. A marker fails
    when the body set finds its target visible at a tick of the batch's
    hold while its viewer isn't sent it, those only the hull set would fail
    count beside, and one the body set never sees is unplaced. It passes
    when it ran cleanly and judges no gate
--]]

function Openings.openings(limit: number?): (boolean, string)
	-- Required here, so this module's pure parts load without the dev game, as its cases load them
	local Fleet: any = require(ServerScriptService.Server.Bots.Fleet)
	local Game: any = require(ServerScriptService.Server.Game)

	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	Fleet.start()
	if #Fleet.entries() > 0 then
		return false, `another run's {#Fleet.entries()} bots are still on the server`
	end

	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		return false, "Workspace.TestContent is missing, so the dev game's casts take no platform laid"
	end

	local all: { BasePart }, missing: { string } = Content.markers()
	if #missing > 0 then
		return false, `the marker folders {table.concat(missing, ", ")} are missing`
	end

	local count: number = #all
	if limit then
		count = math.min(limit, count)
	end

	local include: { Instance }? = shared.collision.include
	if not include then
		return false, "the dev game's collision names no parts for the openings' casts to meet"
	end

	local params: RaycastParams = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	params.RespectCanCollide = true

	local function free(origin: Vector3, direction: Vector3): number
		local hit: RaycastResult? = Workspace:Raycast(origin, direction, params)
		if hit then
			return hit.Distance
		end

		return direction.Magnitude
	end

	local sizes: Sizes = {
		probe = PROBE,
		view = VIEW,
		margin = MARGIN,
		inside = INSIDE,
		radius = shared.step.radius,
		standing = shared.step.standing,
		eye = shared.step.eyeStanding,
	}

	-- Every pair placed before any platform is laid, so no platform meets another opening's casts
	local openings: { Opening } = {}
	for index: number = 1, count do
		local marker: BasePart = all[index]
		table.insert(openings, {
			marker = marker,
			placement = Markers.place(marker.CFrame, free, sizes),
			target = nil,
			viewer = nil,
			key = nil,
			held = {},
			stop = nil,
			seen = false,
			failed = false,
			hullFailed = false,
			failOpens = 0,
		})
	end

	-- Required past the refusals, whose cases stand in for the dev game and its fleet, which Run's own requires load
	local Run: any = require(ServerScriptService.Server.Bots.Run)
	local workers: number = Run.workers()

	-- Each view is homed when it is made, so the mode is set before any bot joins, and put back off once they are gone
	if workers > 0 then
		Relay.useWorkers(ON_WORKERS)
	end

	local blocked: Blocked = Engine.occlusion(settings.antiEsp.include)
	local folder: Folder = Instance.new("Folder")
	folder.Name = FOLDER
	folder.Parent = testContent

	local holding: boolean = false
	local problems: { string } = {}
	local bodySeen: Sighting = Episodes.sighting(BODY_SET)
	local hullSeen: Sighting = Episodes.sighting(HULL_SET)

	-- One relay tick of an opening's viewer: its hold set, and while the batch holds, its target tested on both sets
	local function sink(opening: Opening, data: buffer)
		Hold.apply(opening.held, Tread.decode(VERSION, "tap", data))

		local target: Tread.Character? = opening.target
		local viewer: Tread.Character? = opening.viewer
		local key: Key? = opening.key
		if not holding or not target or not viewer or key == nil then
			return
		end

		local slot: number, generation: number = LifeOf(target)
		local unsent: boolean = opening.held[slot] ~= generation
		Look.sight(bodySeen, hullSeen, viewer:getState().eye, target:getState(), blocked)

		if bodySeen.visible then
			opening.seen = true
			opening.failed = opening.failed or unsent
		end

		opening.hullFailed = opening.hullFailed or (hullSeen.visible and unsent)

		if AntiEsp.reason(key, slot) == "FailOpen" then
			opening.failOpens += 1
		end
	end

	local function build(opening: Opening, index: number)
		local placement: Placement = opening.placement
		Content.platform(placement.target, folder)
		Content.platform(placement.viewer, folder)

		local lift: Vector3 = Vector3.new(0, LIFT, 0)
		local target: any = Fleet.add({
			name = `Opening{index}Target`,
			group = OPENINGS_GROUP,
			at = CFrame.new(placement.target + lift),
			steer = Programs.idle(),
			faults = nil,
			seed = SEED,
		})

		local viewer: any = Fleet.add({
			name = `Opening{index}Viewer`,
			group = OPENINGS_GROUP,
			at = CFrame.new(placement.viewer + lift),
			steer = Programs.idle(),
			faults = nil,
			seed = SEED,
		})

		opening.target = target.character
		opening.viewer = viewer.character
		opening.key = viewer.volt

		-- Straight after the viewer is built, so its sink hears its first reveal; disconnected after the batch
		Hold.seed(opening.held, Tread.decode(VERSION, "keyframe", server:keyframe(viewer.volt)))
		opening.stop = server:observe(viewer.volt, function (_: number, data: buffer)
			sink(opening, data)
		end)
	end

	local ran: boolean, failure: any = pcall(function ()
		for first: number = 1, #openings, BATCH do
			local last: number = math.min(first + BATCH - 1, #openings)
			for index: number = first, last do
				build(openings[index], index)
			end

			task.wait(SETTLE)

			-- Once the first batch's views are made, so the line counts where they went
			if first == 1 then
				print(Run.mode(LABEL, ON_WORKERS))
			end

			holding = true
			task.wait(HOLD)
			holding = false

			for index: number = first, last do
				local stop: (() -> ())? = openings[index].stop
				if stop then
					stop()
				end
			end

			for _, problem: string in Fleet.clear() do
				table.insert(problems, problem)
			end

			folder:ClearAllChildren()
		end
	end)

	-- Everything it made goes, whatever the batches did
	holding = false
	for _, opening: Opening in openings do
		local stop: (() -> ())? = opening.stop
		if stop then
			stop()
		end
	end

	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	folder:Destroy()

	-- So a real player who joins after the check keeps their view in process
	if workers > 0 then
		Relay.useWorkers(false)
	end

	if not ran then
		table.insert(problems, `it threw: {failure}`)
	end

	local failed: { string } = {}
	local unplaced: { string } = {}
	local hullOnly: number = 0 -- Markers only the hull set would have failed
	local failOpens: number = 0
	for _, opening: Opening in openings do
		failOpens += opening.failOpens

		if opening.failed then
			table.insert(failed, opening.marker:GetFullName())
		elseif not opening.seen then
			table.insert(unplaced, opening.marker:GetFullName())
		end

		if opening.hullFailed and not opening.failed then
			hullOnly += 1
		end
	end

	local parts: { string } = {
		`{#openings} of {#all} markers`,
		`{#failed} failed {table.concat(failed, ", ")}`,
		`{hullOnly} only the hull set would have failed`,
		`{#unplaced} unplaced {table.concat(unplaced, ", ")}`,
		`{failOpens} fail-open ticks`,
	}

	for _, problem: string in problems do
		table.insert(parts, problem)
	end

	local line: string = `{LABEL}: {table.concat(parts, SEPARATOR)}`
	print(line)

	return #problems == 0, line
end

return Openings
