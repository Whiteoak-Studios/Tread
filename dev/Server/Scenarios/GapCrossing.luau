--[[
    The 2-stud gap check: the real player set down facing two walls while a bot
    sprints behind them across the gap and back, each crossing's reveal, its
    past, the client's draw, the frozen rig's jump and the hold a line each
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Engine = require(Packages.Tread.Step.Engine)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local ClientLines = require(ServerScriptService.Server.Bots.ClientLines)
local Crossings = require(ServerScriptService.Server.Crossings)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Gap = require(ServerScriptService.Server.Gap)
local GapLine = require(ReplicatedStorage.Shared.Dev.GapLine)
local LifeOf = require(ServerScriptService.Server.Functions.LifeOf)
local Reveals = require(ServerScriptService.Server.Reveals)
local WaitFor = require(ServerScriptService.Server.Functions.WaitFor)

local Config = require(ServerScriptService.Server.Config.GapCrossing)
local GRACE: number = require(ServerScriptService.Server.Config.Reveals).grace

local CROSSINGS: number = Config.crossings
local ZONE: number = Config.zone
local LIFT: Vector3 = Vector3.new(0, Config.lift, 0)
local LANDED: number = Config.landed
local SETTLE: number = Config.settle
local SLACK: number = Config.slack
local SECONDS: number = Config.seconds
local WAIT: number = Config.wait
local RATE: { perSecond: number, burst: number } = Config.rate
local SEED: number = Config.seed
local VERSION: number = Tread.CODEC_VERSION
local FOLDER: string = "GapCrossing" -- The folder under the test content it lays its floor and walls in
local GROUP: string = "gap" -- What the fleet's entries call its bot
local TARGET: string = "GapTarget" -- The bot's name
local ALONG: Vector3 = Vector3.new(0, 0, 1) -- The path's way, which the target starts along
local SEPARATOR: string = "; " -- Between the problems in one report

type Context = Crossings.Context
type Motion = Crossings.Motion

-- What the check made, which its clean-up ends whatever it did
type Made = {
	parts: { Instance },
	stops: { () -> () }, -- Each listener's and tap's disconnect
	moved: boolean, -- Whether the real player was set down, so it is respawned after
}

--[[
    One pass: the viewer set down at its spot and settled, the target built
    in the open at the path's -Z end and settled, then sent across and back.
    Every relay tick of the viewer's tap is tracked, each crossing's window
    opens for the client while the target is in the zone, and each
    crossing's line prints as it ends. Gives its crossings, and adds what
    went wrong to the problems
--]]

local function pass(context: Context, at: Gap.Pass, made: Made, problems: { string }): { Gap.Crossing }
	local server: Tread.Server = context.server
	local player: Player = context.player
	local character: Tread.Character = context.character
	local gapZ: number = context.layout.center.Z
	local crossings: { Gap.Crossing } = {}

	character:teleport(CFrame.lookAlong(at.spot + LIFT, at.look))
	local landed: boolean = WaitFor(SECONDS, function (): boolean
		local offset: Vector3 = character:getState().root - at.spot

		return Vector3.new(offset.X, 0, offset.Z).Magnitude <= LANDED
	end)

	if not landed then
		table.insert(problems, `{at.name}: {player.Name}'s teleport to the spot did not land within {SECONDS} s`)
		return crossings
	end

	task.wait(SETTLE)
	local spot: Vector3 = character:getState().root

	local motion: Motion = {
		going = false,
		direction = 1,
		turns = 0,
		near = gapZ - at.reach,
		far = gapZ + at.reach,
	}

	local start: Vector3 = Vector3.new(at.path, context.layout.center.Y, motion.near) + LIFT
	local entry: Fleet.Entry = Fleet.add({
		name = TARGET,
		group = GROUP,
		at = CFrame.lookAlong(start, ALONG),
		steer = Crossings.steer(motion),
		faults = nil,
		seed = SEED,
	})

	local target: Tread.Character = entry.character
	local slot: number, generation: number = LifeOf(target)
	Workspace:SetAttribute(GapLine.SLOT, slot)

	local kind: string = at.distance <= context.nearRadius and "near" or "far"
	local current: Gap.Crossing = Gap.crossing(at.name, kind, 1, motion.direction)
	local bodyPair: Reveals.Pair = Reveals.pair()
	local episodes: { Reveals.Episode } = {}
	local held: Reveals.Held = {}
	local bodySeen: Reveals.Sighting = Reveals.sighting("body")
	local hullSeen: Reveals.Sighting = Reveals.sighting("hull")
	local seen: Gap.Seen =
		{ tick = 0, zone = false, hull = false, body = false, reason = "", revealed = nil, hid = false }
	local moved: number = 0
	local turned: number = 0

	-- Seeded and connected straight after the target is built, so the sink hears its first reveal
	Reveals.seed(held, Tread.decode(VERSION, "keyframe", server:keyframe(player)))
	local stop: () -> () = server:observe(player, function (tick: number, data: buffer)
		local frame: { [string]: any } = Tread.decode(VERSION, "tap", data)
		Reveals.apply(held, frame)

		local viewer: Tread.State = character:getState()
		moved = math.max(moved, (viewer.root - spot).Magnitude)
		turned = math.max(turned, Crossings.lookOff(viewer.look, at.look))

		local state: Tread.State = target:getState()
		local reason: string = AntiEsp.reason(player, slot)
		Reveals.sight(bodySeen, hullSeen, viewer.eye, state, context.blocked)
		bodySeen.tick = tick
		bodySeen.sent = held[slot] == generation
		bodySeen.reason = reason
		Reveals.track(bodyPair, bodySeen, GRACE, episodes, player.Name, TARGET, true)

		local revealed: { number }?, hid: boolean = Gap.carried(frame, slot, generation)
		seen.tick = tick
		seen.zone = math.abs(state.root.Z - gapZ) <= ZONE
		seen.hull = hullSeen.visible
		seen.body = bodySeen.visible
		seen.reason = reason
		seen.revealed = revealed
		seen.hid = hid
		Gap.track(current, seen)
	end)

	table.insert(made.stops, stop)

	local sprinting: number = CROSSINGS * 2 * at.reach / context.sprint
	local deadline: number = os.clock() + SETTLE + sprinting * SLACK + CROSSINGS * WAIT
	task.wait(SETTLE)
	motion.going = true

	local windowed: boolean = false -- Whether this crossing's window has opened
	local open: boolean = false -- Whether it is open now
	while RunService.Heartbeat:Wait() do
		local inZone: boolean = math.abs(target:getState().root.Z - gapZ) <= ZONE
		if inZone and not windowed then
			context.probe.start({})
			windowed = true
			open = true
		end

		local ended: boolean = motion.turns >= current.index or not motion.going
		if open and (ended or not inZone) then
			open = false
			context.probe.stop({})
			Crossings.hear(current, context)
		end

		local late: boolean = os.clock() >= deadline
		if ended or late then
			Crossings.finish(current, context, episodes, target)
			table.insert(crossings, current)
		end

		if late then
			table.insert(problems, `{at.name}: crossing {current.index} had not ended within its deadline`)
			break
		elseif not ended then
			continue
		elseif not motion.going then
			break
		end

		current = Gap.crossing(at.name, kind, motion.turns + 1, motion.direction)
		bodyPair = Reveals.pair()
		episodes = {}
		windowed = false
	end

	stop()
	Workspace:SetAttribute(GapLine.SLOT, nil)
	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	Crossings.steady(context, at, moved, turned, problems)

	return crossings
end

-- Every pass in turn, then the line that sums their crossings
local function drive(context: Context, made: Made, problems: { string }): string
	made.moved = true

	local all: { Gap.Crossing } = {}
	for _, at: Gap.Pass in context.layout.passes do
		for _, crossing: Gap.Crossing in pass(context, at, made, problems) do
			table.insert(all, crossing)
		end
	end

	return Crossings.tally(all, context, problems)
end

return function (): (boolean, string | nil)
	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	Fleet.start()
	if #Fleet.entries() > 0 then
		return false, `another run's {#Fleet.entries()} bots are still on the server`
	end

	local player: Player?, character: Tread.Character? = Game.firstPlayer()
	if not player or not character then
		return false, "no real player has a character to set down as the viewer"
	end

	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	local cityBlock: Instance? = testContent and testContent:FindFirstChild("CityBlock")
	local occluders: Instance? = cityBlock and cityBlock:FindFirstChild("Occluders")
	if not testContent or not occluders then
		return false, "Workspace.TestContent.CityBlock.Occluders is missing, so no wall this lays would hide anything"
	end

	local layout: Gap.Layout = Gap.layout(Config)
	local folder: Folder = Instance.new("Folder")
	folder.Name = FOLDER

	-- The floor collides and rays meet it, and the walls are only seen
	local canCollide: boolean, canQuery: boolean = true, true
	Anchored("Floor", layout.floor.size, CFrame.new(layout.floor.center), canCollide, canQuery, folder)

	canCollide, canQuery = false, false
	for index: number, wall: Gap.Part in layout.walls do
		Anchored(`Wall{index}`, wall.size, CFrame.new(wall.center), canCollide, canQuery, folder)
	end

	folder.Parent = testContent

	local made: Made = { parts = { folder }, stops = {}, moved = false }

	-- Rays alone meet each occluder
	canCollide, canQuery = false, true
	for index: number, occluder: Gap.Part in layout.occluders do
		local at: CFrame = CFrame.new(occluder.center)
		table.insert(made.parts, Anchored(`GapOccluder{index}`, occluder.size, at, canCollide, canQuery, occluders))
	end

	local window: ClientLines.Window = ClientLines.new(GapLine.ATTRIBUTE, WAIT)
	table.insert(made.stops, ClientLines.listen(window, RATE))

	local relay: { read past: boolean? }? = settings.relay
	local cone: number? = nil
	local outOfView: { rate: number, cone: number, radius: number }? = settings.tiers.outOfView
	if outOfView then
		cone = outOfView.cone
	end

	local context: Context = {
		server = server,
		player = player,
		character = character,
		layout = layout,
		blocked = Engine.occlusion(settings.antiEsp.include),
		window = window,
		probe = ClientLines.probe(window, nil),
		sprint = shared.step.sprint,
		rate = shared.rates.relay,
		nearRadius = settings.antiEsp.nearRadius,
		cone = cone,
		pastOn = relay ~= nil and relay.past == true,
	}

	local problems: { string } = {}
	local ran: boolean, result: any = pcall(drive, context, made, problems)

	-- Everything it made goes, whatever the passes did
	for _, stop: () -> () in made.stops do
		stop()
	end

	Workspace:SetAttribute(GapLine.SLOT, nil)
	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	for _, instance: Instance in made.parts do
		instance:Destroy()
	end

	if made.moved then
		local respawned: boolean, failure: any = pcall(Game.respawn, player)
		if not respawned then
			table.insert(problems, `{player.Name} was not respawned: {failure}`)
		end
	end

	local line: string = ""
	if ran then
		line = result
	else
		table.insert(problems, `the check threw: {result}`)
	end

	for _, problem: string in window.problems do
		table.insert(problems, problem)
	end

	print(`GapCrossing: {line}`)

	if #problems > 0 then
		return false, `{line}{SEPARATOR}{table.concat(problems, SEPARATOR)}`
	end

	return true, line
end
