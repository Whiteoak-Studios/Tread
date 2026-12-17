--[[
    How a run stands on the running dev server: the relay workers it
    started, the relay mode line and a load whose bots missed the workers,
    and how far a scenario's areas move
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Relay = require(Packages.Tread.Server.Relay)
local Tick = require(Packages.Tread.Server.Tick)

local Common = require(script.Parent.Common)
local Config = require(ServerScriptService.Server.Bots.Config)
local Game = require(ServerScriptService.Server.Game)
local Spawns = require(ServerScriptService.Server.Spawns)

local VIEWS: string = "/" -- Between the workers' view counts

type Scenario = Config.Scenario

local Setup = {}

-- How many relay workers the running dev server started with, 0 for none
function Setup.workers(): number
	local _, _, settings: Tread.ServerSettings = Game.get()
	local relay: { read workers: number? }? = settings.relay
	if relay and relay.workers then
		return relay.workers
	end

	return 0
end

--[[
    How far a scenario's areas move so its viewer point lands on the first
    real player's character, or nowhere when no real player has one
--]]

local function viewerOffset(server: Tread.Server, viewer: Vector3): Vector3
	-- Whiteoak TODO: set the real players down at the viewer point with character:teleport once step 3 adds it, as
	-- the A0 arm does, in place of moving the scenario's areas to them
	local character: Tread.Character? = Common.followed(server)
	if not character then
		return Vector3.zero
	end

	return character:getState().root - viewer
end

--[[
    How far a scenario's areas move: a following scenario's so its viewer
    point lands on the plaza's first spawn point when fixed, as every step
    benchmark half's does, and on the first real player's character
    otherwise, and a scenario that follows no one's nowhere
--]]

function Setup.offset(scenario: Scenario, fixed: boolean): Vector3
	if not scenario.follow then
		return Vector3.zero
	elseif fixed then
		return Spawns.first() - scenario.viewer
	end

	return viewerOffset(Game.get(), scenario.viewer)
end

--[[
    The line naming a run's relay mode at its window's start: the workers
    the server started, whether this load has its bots' views on them, which
    one asking for them on a server with none says it doesn't, how many
    views are in process and on each worker, and whether the split by stage
    and the relay's clocks are on
--]]

function Setup.modeLine(
	label: string,
	started: number,
	asked: boolean?,
	inProcess: number,
	views: { number },
	split: boolean,
	clocks: boolean
): string
	local inside: string = `views {inProcess} in process`
	local levers: string = `split {Common.onOff(split)}, relay clocks {Common.onOff(clocks)}`
	if started == 0 then
		local mode: string = "no relay workers started"
		if asked then
			mode = `{mode}, so this load, which asked for them, runs serial`
		end

		return `{label} mode: {mode}; {inside}; {levers}`
	end

	local on: string = "off"
	if asked then
		on = "on"
	end

	local homes: string = `{table.concat(views, VIEWS)} on the workers`

	return `{label} mode: {started} relay workers started, {on} for this load; {inside}, {homes}; {levers}`
end

--[[
    The mode line of a run or a harness as the running server stands: the
    relay workers it started, the views in process and on each worker, and
    the split by stage and the relay's clocks as the server has them
--]]

function Setup.mode(label: string, asked: boolean): string
	local _, _, settings: Tread.ServerSettings = Game.get()
	local relay: { read clocks: boolean? }? = settings.relay
	local clocks: boolean = relay ~= nil and relay.clocks == true
	local inProcess: number, views: { number } = Relay.homes()

	return Setup.modeLine(label, Setup.workers(), asked, inProcess, views, Tick.splitOn(), clocks)
end

--[[
    Why a load whose bots' views asked for the relay's workers, on a server
    that started some, failed: the views in process past the real players',
    each a bot's that missed them. Nil when none did, or when the load asked
    for none or the server started none
--]]

function Setup.missed(asked: boolean, started: number, inProcess: number, real: number): string?
	if not asked or started == 0 or inProcess <= real then
		return nil
	end

	return `{inProcess - real} of its bots' views stayed in process, though it asked for the {started} relay workers`
end

return Setup
