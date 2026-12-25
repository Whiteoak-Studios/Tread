--[[
    One seeded run of a scenario: its bodies laid out and driven, its start
    line, warm-up and window with any probe beside it, then everything it
    made removed and checked gone, whatever the run did
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local Relay = require(Packages.Tread.Server.Relay)
local Stages = require(Packages.Tread.Server.Stages)

local BotTypes = require(ServerScriptService.Server.Bots.Config.Types.Bot)
local Common = require(script.Parent.Common)
local Compare = require(ServerScriptService.Server.Bots.Compare)
local Config = require(ServerScriptService.Server.Bots.Config)
local Drove = require(script.Parent.Drove)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Layout = require(script.Parent.Layout)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Seeded = require(ServerScriptService.Server.Bots.Seeded)
local Setup = require(script.Parent.Setup)
local Spawn = require(script.Parent.Spawn)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)
local Window = require(script.Parent.Window)

local SEPARATOR: string = "; " -- Between the parts of one line

type Driven = Types.Driven
type Figures = Compare.Figures
type Group = Config.Group
type Laid = Types.Laid
type Made = Types.Made
type Probe = Types.Probe
type Samples = Types.Samples
type Scenario = Config.Scenario
type Timing = Config.Timing

local Seed = {}

-- Steers an awake NPC by its program from where its body stands, as a bot's client side steers from its OwnerState
local function steerNpc(driven: Driven, tick: number)
	local steer: Programs.Steer? = driven.steer
	if not steer then
		return
	end

	local root: Vector3 = driven.npc:getState().root
	steer(driven.command, tick, vector.create(root.X, root.Y, root.Z))
	driven.npc:command(driven.command)
end

-- Runs where an NPC's steer raised its error, so its warning keeps the stack
local function warnNpc(message: any)
	warn(`An NPC's program threw, and the other NPCs were still steered: {debug.traceback(tostring(message), 2)}`)
end

--[[
    The line a seed's warm-up starts on: the real players in, the relay's
    two levers as the running server's settings hold them, any render
    distance every viewer was set to, the floors laid, the NPCs awake and
    the sleepers made of those its groups ask for
--]]

local function startLine(
	label: string,
	scenario: Scenario,
	offset: Vector3,
	floored: number,
	made: Made,
	distance: number?
): string
	local server: Tread.Server, _, settings: Tread.ServerSettings = Game.get()
	local relay: { read changes: boolean? }? = settings.relay
	local asked: number = 0

	for _, group: Group in scenario.groups do
		if group.kind == "sleeper" then
			asked += group.count
		end
	end

	local real: string = `{#Players:GetPlayers()} real players in`
	local levers: string =
		`outOfView {Common.onOff(settings.tiers.outOfView)}, changes {Common.onOff(relay and relay.changes)}`
	if distance then
		levers = `{levers}, every viewer's render distance {distance} studs`
	end

	local bodies: string =
		`{floored} floors laid, {server:stats().npcs} NPCs awake, {#made.sleepers} sleepers made of {asked}`

	return `{label}: starting with {real}, {levers}, {bodies}, its areas moved {offset}`
end

--[[
    Removes every body the run made, the NPCs' driver first, each under its
    own pcall, and checks that the handle lists none of them after
--]]

local function removeAll(server: Tread.Server, made: Made, problems: { string })
	local stopDriver: (() -> ())? = made.stopDriver
	if stopDriver then
		stopDriver()
	end

	local ours: { [any]: string } = {} -- Each NPC's and sleeper's group, by its handle

	for _, driven: Driven in made.npcs do
		ours[driven.npc] = driven.group

		local ended: boolean, failure: any = pcall(driven.npc.destroy, driven.npc)
		if not ended then
			table.insert(problems, `one of {driven.group}'s NPCs was not destroyed: {failure}`)
		end
	end

	for _, laid: Laid in made.sleepers do
		ours[laid.sleeper] = laid.group

		local ended: boolean, failure: any = pcall(laid.sleeper.destroy, laid.sleeper)
		if not ended then
			table.insert(problems, `one of {laid.group}'s sleepers was not destroyed: {failure}`)
		end
	end

	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	local left: { [string]: number } = {}
	for _, target: Tread.Target in server:getAll() do
		local owner: any = (target :: any).player
		local group: string? = ours[target]

		if group then
			left[group] = (left[group] or 0) + 1
		elseif owner ~= nil and made.groups[owner] ~= nil then
			table.insert(problems, `{owner.Name}'s character is still on the server`)
		end
	end

	for group: string, count: number in left do
		table.insert(problems, `{count} of {group}'s NPCs or sleepers are still on the server`)
	end
end

--[[
    One seeded run: the relay's mode set for the views its bots make, the
    layout with every viewer at any render distance given, the warm-up, the
    window with any probe beside it, a check that no bot's view missed the
    workers it asked for, and then the removal of everything it made,
    checked against what the handle lists, the real players put back and
    the mode off again. A probe that started is stopped whatever happened.
    A fixed run, a step benchmark half, stands on the plaza's spawn and
    tracks the real player from it. It gives the figures its window's lines
    carry too, nil when none ran
--]]

function Seed.runSeed(
	name: string,
	scenario: Scenario,
	seed: number,
	timing: Timing,
	probe: Probe?,
	distance: number?,
	asked: boolean,
	fixed: boolean
): (boolean, string, Figures?)
	local label: string = `Bots {name} seed {seed}`
	local server: Tread.Server = Game.get()
	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		return false, `{label}: Workspace.TestContent is missing, so the dev game's casts take no floor laid`, nil
	elseif #Fleet.entries() > 0 then
		return false, `{label}: another run's {#Fleet.entries()} bots are still on the server`, nil
	end

	local params: RaycastParams = Layout.castParams(testContent)
	local overlap: OverlapParams = Layout.overlapParams(testContent)
	local seeded: Seeded.Seeded = Seeded.new(seed)
	local offset: Vector3 = Setup.offset(scenario, fixed)

	-- The point a fixed run's real player is measured from, where its viewer point lands
	local point: Vector3? = nil
	if fixed then
		point = scenario.viewer + offset
	end

	local made: Made = {
		floors = nil,
		groups = {},
		bots = {},
		npcs = {},
		sleepers = {},
		reports = {},
		stopReports = nil,
		stopDriver = nil,
		stopRates = nil,
		stopDiagnostics = nil,
		beats = nil,
		steps = nil,
		probing = nil,
		viewers = {},
	}

	local problems: { string } = {}

	made.stopReports = server:onReport(function (player: (Player | Tread.Bot)?, kind: string, _: number | string)
		if player == nil then
			return
		end

		local group: string? = made.groups[player :: Volt.Bot]
		if group then
			local kinds: { [string]: number } = made.reports[group] or {}
			made.reports[group] = kinds
			kinds[kind] = (kinds[kind] or 0) + 1
		end

		-- A bot's body's state can't tell a stand-in from its own command, so its read takes this report's word
		if kind == "standIn" then
			local bot: BotTypes.Bot? = made.bots[player :: Volt.Bot]
			if bot then
				bot:stoodIn()
			end
		end
	end)

	-- Each NPC under its own xpcall, so one whose program throws stops none after it
	made.stopDriver = Fleet.onTick(function (tick: number)
		for _, driven: Driven in made.npcs do
			xpcall(steerNpc, warnNpc, driven, tick)
		end
	end)

	-- Each view is homed when it is made, so the mode is set before any bot joins, and put back off once they are gone
	local workers: number = Setup.workers()

	local ran: boolean, result: any, figures: any = pcall(function (): (string, Figures)
		if workers > 0 then
			Relay.useWorkers(asked)
		end

		local folder: Folder, floored: number = Layout.layFloors(scenario, offset, testContent, params)
		made.floors = folder

		if not scenario.storm then
			Spawn.spawnAll(scenario, seeded, offset, made, params, overlap)
			Spawn.setViewers(distance, made)
		end

		print(startLine(label, scenario, offset, floored, made, distance))
		task.wait(timing.warmup)

		-- The read the window's first change counts from
		server:stats()
		made.stopRates = Stages.watchRates()
		local first: Stages.Counts = Stages.counts()

		if probe then
			probe.start(Fleet.entries())
			made.probing = probe
		end

		if scenario.storm then
			Spawn.spawnAll(scenario, seeded, offset, made, params, overlap)
			Spawn.setViewers(distance, made)
		end

		local line: string, samples: Samples, carried: Figures =
			Window.window(label, scenario, timing, made, asked, point, first)

		-- Every view the load made is homed by now, a join storm's included, and none has gone yet
		local inProcess: number = Relay.homes()
		local missed: string? = Setup.missed(asked, workers, inProcess, #Players:GetPlayers())
		if missed then
			table.insert(problems, missed)
		end

		Drove.drove(label, scenario, made, problems)

		if probe then
			made.probing = nil
			print(`{label} probe: {probe.stop(samples)}`)
		end

		return line, carried
	end)

	local taken: Figures? = nil
	if ran then
		print(result)
		taken = figures
	else
		table.insert(problems, `it threw: {result}`)
	end

	-- Everything it made goes, whatever the run did
	local stopDiagnostics: (() -> ())? = made.stopDiagnostics
	if stopDiagnostics then
		stopDiagnostics()
	end

	local stopRates: (() -> ())? = made.stopRates
	if stopRates then
		stopRates()
	end

	local probing: Probe? = made.probing
	if probing then
		local stopped: boolean, stopFailure: any = pcall(probing.stop, {})
		if not stopped then
			table.insert(problems, `its probe did not stop: {stopFailure}`)
		end
	end

	local beats: RBXScriptConnection? = made.beats
	if beats then
		beats:Disconnect()
	end

	local steps: RBXScriptConnection? = made.steps
	if steps then
		steps:Disconnect()
	end

	local stopReports: (() -> ())? = made.stopReports
	if stopReports then
		stopReports()
	end

	Spawn.restoreViewers(made, problems)
	removeAll(server, made, problems)

	local floors: Folder? = made.floors
	if floors then
		floors:Destroy()
	end

	-- So a real player who joins between loads keeps their view in process
	if workers > 0 then
		Relay.useWorkers(false)
	end

	if #problems > 0 then
		return false, `{label}: {table.concat(problems, SEPARATOR)}`, taken
	end

	return true, `{label}: drove and cleaned up`, taken
end

return Seed
