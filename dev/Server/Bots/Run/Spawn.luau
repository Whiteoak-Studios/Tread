--[[
    A run's bodies built from its one seeded generator, each bot with its
    faults and any cheat's windows and each NPC with its program, and every
    viewer's render distance set for the run and put back after it
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Command = require(Packages.Tread.Codec.Command)
local Relay = require(Packages.Tread.Server.Relay)

local BotTypes = require(ServerScriptService.Server.Bots.Config.Types.Bot)
local Cells = require(ServerScriptService.Server.Bots.Cells)
local Config = require(ServerScriptService.Server.Bots.Config)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Layout = require(script.Parent.Layout)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local EVERY: number = require(ServerScriptService.Server.Bots.Config).cheats.every
local HOLDS: { number } = require(ServerScriptService.Server.Bots.Config).cheats.holds
local AHEAD: { number } = require(ServerScriptService.Server.Bots.Config).cheats.ahead
local DROPS: number = require(ServerScriptService.Server.Bots.Config).cheats.drops
local FREEZE: number = require(ServerScriptService.Server.Bots.Config).cheats.freeze
local BATCH: number = require(ServerScriptService.Server.Bots.Config).spawn.batch
local SEED_BOUND: number = Layout.SEED_BOUND

type Area = Config.Area
type Driven = Types.Driven
type Group = Config.Group
type Made = Types.Made
type Scenario = Config.Scenario

local Spawn = {}

-- Seconds as ticks, at least one
local function ticksOf(seconds: number, context: BotTypes.Context): number
	return math.max(1, math.round(seconds * context.simulation))
end

--[[
    A cheat's windows for one bot, its first at a seeded tick: a lag switch
    and a relabel hold for each configured length in turn, a freeze sends
    nothing for its length, a crouched bot loses its Moves in a row, and a
    tamper sends one differing second copy. A long move is its program's
--]]

local function cheatOf(kind: Config.Cheat, own: Seeded.Seeded, context: BotTypes.Context): BotTypes.Cheat?
	if kind == "longMove" then
		return nil
	end

	local every: number = ticksOf(EVERY, context)
	local perMove: number = math.ceil(context.simulation / context.relay) -- Ticks each relay tick spans
	local lengths: { number } = { perMove }
	local ahead: { number } = { AHEAD[1] }

	if kind == "lagSwitch" or kind == "relabel" then
		lengths = {}
		for _, seconds: number in HOLDS do
			table.insert(lengths, ticksOf(seconds, context))
		end

		ahead = {}
		for ticks: number = AHEAD[1], AHEAD[2] do
			table.insert(ahead, ticks)
		end
	elseif kind == "freeze" then
		lengths = { ticksOf(FREEZE, context) }
	elseif kind == "crouchLoss" then
		lengths = { DROPS * perMove }
	end

	return { kind = kind, every = every, phase = own:integer(0, every - 1), lengths = lengths, ahead = ahead }
end

-- A group's bot's faults, its lag and loss drawn from the group's ranges and its cheat's windows from its generator
local function faultsOf(group: Group, own: Seeded.Seeded, context: BotTypes.Context): BotTypes.Faults
	local faults: BotTypes.Faults = { lag = 0, loss = 0, cheat = nil }
	local lag: { number }? = group.lag
	local loss: { number }? = group.loss
	local cheat: Config.Cheat? = group.cheat

	if lag then
		faults.lag = math.round(own:number(lag[1], lag[2]) * context.simulation)
	end

	if loss then
		faults.loss = own:number(loss[1], loss[2])
	end

	if cheat then
		faults.cheat = cheatOf(cheat, own, context)
	end

	return faults
end

--[[
    Parks a moderator bot, as a game parks its moderators, and starts its
    spectate of the bot built in the same place of the group it watches
--]]

local function watch(server: Tread.Server, moderator: Fleet.Entry, watched: { Fleet.Entry }?, place: number)
	local target: Fleet.Entry? = watched and watched[place]
	if not target then
		error(`{moderator.volt.Name} of {moderator.group} has no bot {place} of the group it spectates to watch`, 0)
	end

	moderator.character:setMode("Parked")
	server:spectate(moderator.volt, target.character)
	moderator.watching = target.volt
end

--[[
    Builds an NPC into the run's list before anything else can fail, then
    idles it or gives it its program, which the driver steers it by
--]]

local function addNpc(group: Group, at: CFrame, roam: Area?, own: Seeded.Seeded, gait: Programs.Gait, made: Made)
	local server: Tread.Server = Game.get()
	local npc: Tread.Npc = server:createNpc(at)
	local driven: Driven = {
		npc = npc,
		group = group.name,
		first = at.Position,
		awake = group.awake ~= false,
		steer = nil,
		command = Command.new(),
	}

	table.insert(made.npcs, driven)
	driven.first = npc:getState().root

	if not driven.awake then
		npc:setAwake(false)
	elseif roam then
		driven.steer = Programs.roam(roam, own, gait)
	end
end

--[[
    Builds every group's bodies in order from the run's one seeded
    generator, each with a generator of its own, so a seed puts each body
    at the same start and gives it the same path and the same faults, a
    batch a frame. A bot or an NPC whose standing hull would meet test
    content or a body already built draws its spawn again from a generator
    its own seeds, which draws no other body's numbers. A bot takes its
    group's team and any spectate, and a group in cells keeps each body to
    a cell of its own
--]]

function Spawn.spawnAll(
	scenario: Scenario,
	seeded: Seeded.Seeded,
	offset: Vector3,
	made: Made,
	params: RaycastParams,
	overlap: OverlapParams
)
	local context: BotTypes.Context = Fleet.start()
	local server: Tread.Server, shared: Tread.Shared = Game.get()
	local built: { [string]: { Fleet.Entry } } = {} -- Each bot group's entries in build order, for a spectate to watch
	local width: number = 2 * shared.step.radius
	local standing: Vector3 = Vector3.new(width, shared.step.standing, width)
	local index: number = 0

	for _, group: Group in scenario.groups do
		local spawn: Area = Layout.shifted(group.spawn, offset)
		local roam: Area? = group.roam and Layout.shifted(group.roam, offset)
		local speed: number = shared.step.walk
		local entries: { Fleet.Entry } = {}
		built[group.name] = entries

		-- A sleeper's lying body blocks no one, so it keeps its first draw
		local hull: Vector3? = standing
		if group.kind == "sleeper" then
			hull = nil
		end

		if group.crouch then
			speed = shared.step.crouch
		elseif group.sprint then
			speed = shared.step.sprint
		end

		local gait: Programs.Gait = {
			speed = speed,
			rate = context.simulation,
			sprint = group.sprint == true,
			crouch = group.crouch == true,
			long = group.cheat == "longMove",
		}

		for place: number = 1, group.count do
			index += 1

			-- A cell draws none of the run's numbers, so a seed's bodies draw as many as they would without cells
			local bodySpawn: Area = spawn
			local bodyRoam: Area? = roam
			if group.cells then
				bodySpawn = Cells.cell(spawn, group.count, place)
				if roam then
					bodyRoam = bodySpawn
				end
			end

			local own: Seeded.Seeded = Seeded.new(seeded:integer(1, SEED_BOUND))
			local at: CFrame = Layout.spawnPoint(bodySpawn, own, params, hull, overlap)

			if group.kind == "npc" then
				addNpc(group, at, bodyRoam, own, gait, made)
			elseif group.kind == "sleeper" then
				local sleeper: Tread.Sleeper? = server:createSleeper(at, {})
				if sleeper then
					table.insert(made.sleepers, { sleeper = sleeper, group = group.name })
				end
			else
				local steer: Programs.Steer = Programs.idle()
				if bodyRoam then
					steer = Programs.roam(bodyRoam, own, gait)
				end

				local entry: Fleet.Entry = Fleet.add({
					name = `Bot{index}`,
					group = group.name,
					at = at,
					steer = steer,
					faults = faultsOf(group, own, context),
					seed = own:integer(1, SEED_BOUND),
				})

				made.groups[entry.volt] = group.name
				made.bots[entry.volt] = entry.bot
				table.insert(entries, entry)
				entry.character:setTeam(group.team)

				local spectate: string? = group.spectate
				if spectate then
					watch(server, entry, built[spectate], #entries)
				end
			end

			-- A frame between batches, each bot's client side being a module of its own to load
			if index % BATCH == 0 then
				RunService.Heartbeat:Wait()
			end
		end
	end
end

--[[
    Sets every viewer to a render distance as its client would, none when
    it is nil: each bot's own client side sends it over View, and each real
    player with a character is set on the path View's listener runs
--]]

function Spawn.setViewers(distance: number?, made: Made)
	if not distance then
		return
	end

	for _, entry: Fleet.Entry in Fleet.entries() do
		entry.bot:view(distance)
	end

	for _, player: Player in Players:GetPlayers() do
		if Game.characterOf(player) and not table.find(made.viewers, player) then
			Relay.setDistance(player, distance)
			table.insert(made.viewers, player)
		end
	end
end

--[[
    Puts each real player the run set, and still in, back at the server's
    radius, what a client has before its first View and what the dev
    client's desktop draw distance sends. A bot's view goes with the bot
--]]

function Spawn.restoreViewers(made: Made, problems: { string })
	local _, _, settings: Tread.ServerSettings = Game.get()

	-- Whiteoak TODO: put each player back to the distance its client last sent once Tread's relay gives a viewer's
	-- distance; until then a client set shorter, such as a phone or the dev place's render key, is sent the radius
	for _, player: Player in made.viewers do
		if player.Parent == nil then
			continue
		end

		local restored: boolean, failure: any = pcall(Relay.setDistance, player, settings.relevancy.leave)
		if not restored then
			table.insert(problems, `{player.Name}'s render distance was not put back: {failure}`)
		end
	end
end

return Spawn
