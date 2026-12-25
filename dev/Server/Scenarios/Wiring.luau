--[[
    Drives the server's members on the running dev game with Volt bots on a
    floor it builds: anti-ESP behind occluders it places, with verdict memory
    off and on, a sleeper, a body, a teleport, a spectate and a called platform
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Relay = require(Packages.Tread.Server.Relay)
local Spectate = require(Packages.Tread.Server.Spectate)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local Game = require(ServerScriptService.Server.Game)
local VerdictMemory = require(ServerScriptService.Server.VerdictMemory)
local WaitFor = require(ServerScriptService.Server.Functions.WaitFor)

local FLOOR_TOP: number = require(ServerScriptService.Server.Config.Wiring).top
local FLOOR_SIZE: Vector3 = require(ServerScriptService.Server.Config.Wiring).floor
local LIFT: number = require(ServerScriptService.Server.Config.Wiring).lift
local SLEEPER_DROP: number = require(ServerScriptService.Server.Config.Wiring).drop
local PUSH: Vector3 = require(ServerScriptService.Server.Config.Wiring).push
local PLATFORM_ID: number = require(ServerScriptService.Server.Config.Wiring).platform.id
local PLATFORM_SIZE: Vector3 = require(ServerScriptService.Server.Config.Wiring).platform.size
local PLATFORM_RISE: number = require(ServerScriptService.Server.Config.Wiring).platform.rise
local PLATFORM_TOP: number = require(ServerScriptService.Server.Config.Wiring).platform.top
local RIDDEN: number = require(ServerScriptService.Server.Config.Wiring).platform.ridden
local SECONDS: number = require(ServerScriptService.Server.Config.Wiring).seconds
local SETTLE: number = require(ServerScriptService.Server.Config.Wiring).settle
local CLOSE: number = require(ServerScriptService.Server.Config.Wiring).close
local SEPARATOR: string = "; " -- Between the problems in one report
local PROBE_STAGE: string = "wiringProbe"

-- The height over the floor's middle each bot's character is built at, its lift above the floor's top
local BUILT: Vector3 = Vector3.new(0, FLOOR_TOP + LIFT, 0)

-- Where each bot's character is built along the floor, the viewer's target behind the occluder from it
local VIEWER: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.viewer + BUILT
local TARGET: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.target + BUILT
local MODERATOR: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.moderator + BUILT
local VICTIM: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.victim + BUILT
local MOVER: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.mover + BUILT
local MOVED: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.moved + BUILT
local SLEEPER_SPOT: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.sleeper
local SLEEPER: Vector3 = SLEEPER_SPOT + Vector3.new(0, FLOOR_TOP + SLEEPER_DROP, 0)
local PLATFORM_SPOT: Vector3 = require(ServerScriptService.Server.Config.Wiring).spots.platform
local PLATFORM: Vector3 = PLATFORM_SPOT + Vector3.new(0, FLOOR_TOP + PLATFORM_SIZE.Y / 2, 0)

-- Everything one run made on the running handle, all of which it removes whatever its checks did
type Made = {
	targets: number,
	bots: { Volt.Bot },
	characters: { Tread.Character },
	sleeper: Tread.Sleeper?,
	body: Tread.Body?,
	stops: { () -> () }, -- Each callback's disconnect and the platform's removal
	parts: { Instance },
	memory: boolean?, -- Whether verdict memory ran as the run found it, nil until the run turns it on
}

-- The newest tick the history has written, which the probe stage keeps; added once a server, since stages stay
local Present: number = 0
local Probing: boolean = false

--[[
    A bot's character built at a point, the bot and the character kept for
    the clean-up
--]]

local function build(handle: Tread.Server, made: Made, name: string, at: Vector3): Tread.Character
	local bot: Volt.Bot = Volt.addBot(name)
	table.insert(made.bots, bot)

	local character: Tread.Character = handle:create(bot, CFrame.new(at))
	table.insert(made.characters, character)

	return character
end

--[[
    The slot a handle stands in, which the relay is asked about
--]]

local function slotOf(target: any): number
	return target._slot
end

--[[
    Everything once the floor and the occluder stand: each member driven in
    turn and its answer checked, with the figures the report carries
--]]

local function drive(handle: Tread.Server, made: Made, problems: { string }, occluder: Part): string
	if not Probing then
		-- After the history, so its tick is the newest a sample reads at
		handle:addStage(PROBE_STAGE, "history", function (tick: number)
			Present = tick
		end)

		Probing = true
	end

	local viewer: Tread.Character = build(handle, made, "WiringViewer", VIEWER)
	local target: Tread.Character = build(handle, made, "WiringTarget", TARGET)
	local moderator: Tread.Character = build(handle, made, "WiringModerator", MODERATOR)
	local victim: Tread.Character = build(handle, made, "WiringVictim", VICTIM)
	local mover: Tread.Character = build(handle, made, "WiringMover", MOVER)
	local settled: number = os.clock() + SETTLE
	WaitFor(SECONDS, function (): boolean
		return os.clock() >= settled
	end)

	-- 1) Anti-ESP: the target behind the occluder is not sent to the viewer, and is once the occluder goes, then again
	-- with verdict memory on, each occluder on the line between them
	local line: Vector3 = (VIEWER + TARGET) / 2
	local sent: () -> boolean = function (): boolean
		return Relay.isSent(viewer.player, slotOf(target))
	end

	local hidden: boolean, shown: boolean, memory: string = VerdictMemory.check(sent, occluder, line, made, problems)

	-- 2) A sleeper made in the air and moved down to the floor, its shapes following the fall
	local sleeper: Tread.Sleeper? = handle:createSleeper(CFrame.new(SLEEPER), {})
	made.sleeper = sleeper

	local fell: boolean = false
	if not sleeper then
		table.insert(problems, "createSleeper made no sleeper")
	else
		if not table.find(handle:getAll(), sleeper) then
			table.insert(problems, "getAll left out the sleeper")
		end

		local floor: Vector3 = Vector3.new(SLEEPER.X, FLOOR_TOP, SLEEPER.Z)
		sleeper:moveTo(CFrame.new(floor))

		fell = WaitFor(SECONDS, function (): boolean
			local sample: Tread.Sample? = handle:sampleAt(sleeper, Present)

			return sample ~= nil and (sample.position - floor).Magnitude <= CLOSE
		end)

		if not fell then
			table.insert(problems, `the moved sleeper's shapes never reached the floor within {SECONDS} s`)
		end
	end

	-- 3) A death leaves a body in a slot of its own
	local body: Tread.Body = victim:die(PUSH)
	made.body = body
	victim:destroy()

	local index: number? = table.find(made.characters, victim)
	if index then
		table.remove(made.characters, index)
	end

	if slotOf(body) == slotOf(victim) then
		table.insert(problems, "the body took the dead character's slot")
	end

	-- 4) A teleport lands on a later tick and raises onTeleported
	local landed: Tread.Character? = nil
	table.insert(
		made.stops,
		handle:onTeleported(function (character: Tread.Character)
			if character == mover then
				landed = character
			end
		end)
	)

	mover:teleport(CFrame.new(MOVED))
	local teleported: boolean = WaitFor(SECONDS, function (): boolean
		return landed ~= nil
	end)

	local root: Vector3 = mover:getState().root
	if not teleported then
		table.insert(problems, `onTeleported never heard the mover's landing within {SECONDS} s`)
	elseif math.abs(root.X - MOVED.X) > CLOSE or math.abs(root.Z - MOVED.Z) > CLOSE then
		table.insert(problems, `the mover landed at {root}, not {MOVED}`)
	end

	-- 5) A spectate starts and ends between two bots
	handle:spectate(moderator.player, target)
	local watching: boolean = Spectate.targetOf(moderator.player) == target.player
	handle:spectate(moderator.player, nil)

	if not watching or Spectate.targetOf(moderator.player) ~= nil then
		table.insert(problems, "the spectate between the moderator and the target did not start and end")
	end

	-- 6) A platform added, a rider on it, and once called it carries the rider up
	local top: number = PLATFORM_SIZE.Y / 2
	local platform: Tread.Platform = {
		id = PLATFORM_ID,
		boxes = { { center = Vector3.zero, size = PLATFORM_SIZE } },

		path = function (tick: number, calledAt: number?): Vector3
			local risen: number = 0
			if calledAt ~= nil then
				risen = math.min((tick - calledAt) * PLATFORM_RISE, PLATFORM_TOP)
			end

			return PLATFORM + Vector3.new(0, risen, 0)
		end,
	}

	table.insert(made.stops, handle:addPlatform(platform))

	local rider: Tread.Character = build(handle, made, "WiringRider", PLATFORM + Vector3.new(0, top + LIFT, 0))
	local boarded: boolean = WaitFor(SECONDS, function (): boolean
		return rider:getState().platform == PLATFORM_ID
	end)

	local start: number = rider:getState().root.Y
	handle:callPlatform(PLATFORM_ID)

	local rode: boolean = WaitFor(SECONDS, function (): boolean
		local state: Tread.State = rider:getState()

		return state.platform == PLATFORM_ID and state.root.Y > start + RIDDEN
	end)

	if not boarded or not rode then
		table.insert(problems, `the rider boarded the platform {boarded} and rode it up {rode}`)
	end

	local stats: { [string]: any } = handle:stats()
	local anti: string = `anti-ESP {stats.antiEspTests} tests and {stats.antiEspHidden} hidden this second`
	local rise: string = string.format("the rider rose %.2f studs", rider:getState().root.Y - start)

	return `hidden {hidden}, shown {shown}, {memory}, the sleeper fell {fell}, {rise}, {anti}`
end

--[[
    Takes away everything a run made on the running handle, so the dev
    game is left as the run found it, and checks the handle lists the same
    targets it did before
--]]

local function clean(handle: Tread.Server, made: Made, problems: { string })
	for _, stop: () -> () in made.stops do
		stop()
	end

	for _, character: Tread.Character in made.characters do
		character:destroy()
	end

	local sleeper: Tread.Sleeper? = made.sleeper
	if sleeper then
		sleeper:destroy()
	end

	local body: Tread.Body? = made.body
	if body then
		body:destroy()
	end

	for _, bot: Volt.Bot in made.bots do
		Volt.removeBot(bot)
	end

	for _, instance: Instance in made.parts do
		instance:Destroy()
	end

	-- Verdict memory as the run found it, when the checks threw while it was on
	local memory: boolean? = made.memory
	if memory ~= nil then
		AntiEsp.useMemory(memory)
	end

	local left: number = #handle:getAll()
	if left ~= made.targets then
		table.insert(problems, `after the clean-up getAll gave {left} targets, where it gave {made.targets} before`)
	end
end

--[[
    Lays the floor and the first occluder in the test content, drives every
    check, takes away all it made whatever they did, and prints its line
--]]

return function (): (boolean, string | nil)
	local problems: { string } = {}
	local handle: Tread.Server = Game.get()

	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		return false, "Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"
	end

	local folder: Folder = Instance.new("Folder")
	folder.Name = "Wiring"
	local center: Vector3 = Vector3.new(0, FLOOR_TOP - FLOOR_SIZE.Y / 2, 0)
	local canCollide: boolean = true -- Every bot's character stands on it
	local canQuery: boolean = true
	Anchored("Floor", FLOOR_SIZE, CFrame.new(center), canCollide, canQuery, folder)
	folder.Parent = testContent

	local midpoint: Vector3 = (VIEWER + TARGET) / 2
	local occluder: Part = VerdictMemory.place("WiringOccluder", midpoint)

	local made: Made = {
		targets = #handle:getAll(),
		bots = {},
		characters = {},
		sleeper = nil,
		body = nil,
		stops = {},
		parts = { occluder, folder },
		memory = nil,
	}

	local ran: boolean, result: any = pcall(drive, handle, made, problems, occluder)
	local line: string = ""
	if ran then
		line = result
	else
		table.insert(problems, `the checks threw: {result}`)
	end

	-- Everything it made goes, whatever the checks did
	local cleaned: boolean, failure: any = pcall(clean, handle, made, problems)
	if not cleaned then
		table.insert(problems, `taking away what it made threw: {failure}`)
	end

	print(`Wiring: {line}`)

	if #problems > 0 then
		return false, table.concat(problems, SEPARATOR)
	end

	return true, line
end
