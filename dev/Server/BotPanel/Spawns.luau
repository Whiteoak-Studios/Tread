--[[
    The bot panel's spawns: the count of its bots on the server, each built
    a batch a frame on drawn ground, the refusal that tells a player what
    was left out, and the wait for the relay run that makes their views
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Server)

local Tick = require(Packages.Tread.Server.Tick)

local Config = require(ServerScriptService.Server.Bots.Config)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)
local Types = require(ServerScriptService.Server.Config.Types.BotPanel)

local TRIES: number = require(ServerScriptService.Server.Config.BotPanel).tries
local REASON_BYTES: number = require(ServerScriptService.Server.Config.BotPanel).reasonBytes
local HOME_BEATS: number = require(ServerScriptService.Server.Config.BotPanel).homeBeats
local BATCH: number = require(ServerScriptService.Server.Bots.Config).spawn.batch
local LIFT: number = require(ServerScriptService.Server.Bots.Config).spawn.lift
local PROBE: number = require(ServerScriptService.Server.Bots.Config).spawn.probe

local GROUP: string = "panel" -- The fleet group every panel bot belongs to
local TURN: number = 2 * math.pi
local RELAY_STAGE: string = "relay" -- The tick's stage whose run makes each view
local PARTS: string = "; " -- Between the parts of a refusal

type Area = Config.Area
type Behavior = Types.Behavior

local Spawned: number = 0 -- Bots the panel ever built, each bot's own number and seed

local Spawns = {
	made = 0, -- The panel's bots on the server, which the fleet holds alone while there are any
}

-- Tells a player why the panel refused them, cut to what the event carries
function Spawns.refuse(player: Player, reason: string)
	Network.botRefused.fire(player, string.sub(reason, 1, REASON_BYTES))
end

-- A point of the area over ground, on that ground and facing a drawn way, nil when every try is over nothing
local function groundIn(area: Area, own: Seeded.Seeded, params: RaycastParams): CFrame?
	local halfWidth: number = area.size.X / 2
	local halfDepth: number = area.size.Y / 2

	for _ = 1, TRIES do
		local x: number = area.center.X + own:number(-halfWidth, halfWidth)
		local z: number = area.center.Z + own:number(-halfDepth, halfDepth)
		local origin: Vector3 = Vector3.new(x, area.center.Y + PROBE, z)

		-- Cast down from PROBE above the area's height to as far below it
		local hit: RaycastResult? = Workspace:Raycast(origin, Vector3.new(0, -2 * PROBE, 0), params)
		if hit then
			return CFrame.new(x, hit.Position.Y + LIFT, z) * CFrame.Angles(0, own:number(0, TURN), 0)
		end
	end

	return nil
end

-- How a bot of the behavior steers: Idle stands, Walk and Sprint roam the area at their speed
local function steerOf(behavior: Behavior, area: Area, own: Seeded.Seeded, shared: Tread.Shared): Programs.Steer
	if behavior == "Idle" then
		return Programs.idle()
	end

	local sprint: boolean = behavior == "Sprint"
	local speed: number = sprint and shared.step.sprint or shared.step.walk

	return Programs.roam(area, own, {
		speed = speed,
		rate = shared.rates.simulation,
		sprint = sprint,
		crouch = false,
		long = false,
	})
end

--[[
    Builds a spawn's bots a batch a frame, each at a drawn point of the
    area over ground, its own number seeding its draws. A bot whose tries
    all miss the ground, or whose build fails, is left out, and the player
    is told how many of each there were in one refusal
--]]

function Spawns.build(player: Player, area: Area, count: number, behavior: Behavior, testContent: Instance)
	local _, shared: Tread.Shared = Game.get()
	local params: RaycastParams = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { testContent, Workspace.Terrain }
	params.RespectCanCollide = true

	local missed: number, failed: number = 0, 0
	local failure: string? = nil -- The first build's failure

	for index: number = 1, count do
		Spawned += 1

		local own: Seeded.Seeded = Seeded.new(Spawned)
		local at: CFrame? = groundIn(area, own, params)

		if at then
			local plan: Fleet.Plan = {
				name = `PanelBot{Spawned}`,
				group = GROUP,
				at = at,
				steer = steerOf(behavior, area, own, shared),
				faults = nil,
				seed = Spawned,
			}

			local added: boolean, problem: any = pcall(Fleet.add, plan)

			if added then
				Spawns.made += 1
			else
				failed += 1
				failure = failure or tostring(problem)
			end
		else
			missed += 1
		end

		-- A frame between batches, so a large spawn never holds the server past the engine's script timeout
		if index % BATCH == 0 then
			RunService.Heartbeat:Wait()
		end
	end

	local left: { string } = {}
	if missed > 0 then
		table.insert(left, `{missed} found no ground in {TRIES} tries`)
	end

	if failure then
		table.insert(left, `{failed} failed to build, the first with: {failure}`)
	end

	if #left > 0 then
		Spawns.refuse(player, `{count - missed - failed} of the {count} bots were built: {table.concat(left, PARTS)}`)
	end
end

-- Whether the relay stage has run a tick after the one given, by the tick its ring's newest entry was handed
local function relayedAfter(through: number): boolean
	for _, stage: Tick.Stage in Tick.stages() do
		if stage.name == RELAY_STAGE then
			return stage.held > 0 and stage.ticks[(stage.head - 1) % #stage.ticks + 1] > through
		end
	end

	return false
end

--[[
    Waits a Heartbeat at a time, at most HOME_BEATS of them, for the relay
    to run a tick after the one given, whose run makes a view for every
    character made before that tick. It reads only between Heartbeats,
    where the ring's newest entry is always a run, since the entry a
    deferred tick keeps when a later tick skips its rest is followed in the
    same Heartbeat by the later tick's own. It gives whether the run came
--]]

function Spawns.awaitRelay(through: number): boolean
	for _ = 1, HOME_BEATS do
		if relayedAfter(through) then
			return true
		end

		RunService.Heartbeat:Wait()
	end

	return relayedAfter(through)
end

return Spawns
