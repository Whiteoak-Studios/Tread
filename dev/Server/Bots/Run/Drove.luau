--[[
    Whether every group of a run drove, a line a group: its bots' counts,
    motion, holds and reports, its NPCs' motion or its sleepers made, and
    each shortfall a problem of the run's
--]]

--!strict
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local BotTypes = require(ServerScriptService.Server.Bots.Config.Types.Bot)
local Config = require(ServerScriptService.Server.Bots.Config)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Lines = require(script.Parent.Lines)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local MOVED: number = require(ServerScriptService.Server.Bots.Config).moved
local PARTS: string = ", " -- Between a group line's parts

type Driven = Types.Driven
type Group = Config.Group
type Laid = Types.Laid
type Made = Types.Made
type Scenario = Config.Scenario

local Drove = {}

-- Adds one bot's ends of a kind of fault into its group's
local function addRecovery(into: BotTypes.Recovery, from: BotTypes.Recovery)
	into.ended += from.ended
	into.recovered += from.recovered
	into.worst = math.max(into.worst, from.worst)
end

--[[
    A bot group's line: its bots' counts and motion, the holds, for a
    crouched group the ticks its bodies stood up on a crouch, for a frozen
    group its freezes' ends and in a stalled load the stall's, then its
    reports. A moderator's need not hear or send
--]]

local function botsDrove(group: Group, made: Made, problems: { string }, stalled: boolean): string
	local bots: number, heard: number, sent: number, dropped: number, held: number = 0, 0, 0, 0, 0
	local silent: number, moved: number, fastest: number, holds: number, farthest: number = 0, 0, 0, 0, 0
	local uncrouched: number = 0
	local freeze: BotTypes.Recovery = { ended = 0, recovered = 0, worst = 0 }
	local stall: BotTypes.Recovery = { ended = 0, recovered = 0, worst = 0 }

	for _, entry: Fleet.Entry in Fleet.entries() do
		if entry.group ~= group.name then
			continue
		end

		local measure: BotTypes.Measure = entry.bot:measure()
		local first: vector? = measure.first
		local position: vector? = measure.position

		bots += 1
		heard += measure.heard
		sent += measure.sent
		dropped += measure.dropped
		held += measure.held
		fastest = math.max(fastest, measure.fastest)

		if measure.heard == 0 or measure.sent + measure.held + measure.dropped == 0 then
			silent += 1
		end

		if first and position then
			local x: number, z: number = position.x - first.x, position.z - first.z
			moved += math.sqrt(x * x + z * z)
		end

		for _, hold: BotTypes.Hold in measure.holds do
			holds += 1
			farthest = math.max(farthest, hold.moved)
		end

		uncrouched += measure.uncrouched
		addRecovery(freeze, measure.freeze)
		addRecovery(stall, measure.stall)
	end

	local average: number = 0
	if bots > 0 then
		average = moved / bots
	end

	-- A parked moderator's body neither moves nor, unverified, hears an OwnerState, so its group skips the check
	if silent > 0 and not group.spectate then
		table.insert(problems, `{silent} of {group.name}'s {bots} bots heard no OwnerState or sent nothing`)
	elseif group.roam and bots > 0 and average < MOVED then
		table.insert(problems, `{group.name}'s bots moved {average} studs on average, under {MOVED}`)
	end

	local counts: string = `{bots} bots, {heard} OwnerStates heard, {sent} Moves sent, {dropped} lost, {held} held`
	local motion: string = string.format("moved %.2f studs on average, fastest %.2f studs/s", average, fastest)
	local holding: string = string.format("%d holds, the body moving %.2f studs at most in one", holds, farthest)
	local reports: string = HttpService:JSONEncode(made.reports[group.name] or {})
	local parts: { string } = { counts, motion, holding }
	local _, shared: Tread.Shared = Game.get()
	local rate: number = shared.rates.simulation

	if group.crouch then
		table.insert(parts, `{uncrouched} ticks uncrouched on a command that held crouch`)
	end

	if group.cheat == "freeze" then
		table.insert(parts, Lines.recovery("freeze", freeze, rate))
	end

	if stalled then
		table.insert(parts, Lines.recovery("stall", stall, rate))
	end

	table.insert(parts, `reports {reports}`)

	return table.concat(parts, PARTS)
end

-- An NPC group's line: how many, how many awake and how far they moved on average, which an awake roaming group must
local function npcsDrove(group: Group, made: Made, problems: { string }): string
	local count: number, awake: number, moved: number = 0, 0, 0

	for _, driven: Driven in made.npcs do
		if driven.group ~= group.name then
			continue
		end

		local root: Vector3 = driven.npc:getState().root
		local x: number, z: number = root.X - driven.first.X, root.Z - driven.first.Z
		count += 1
		moved += math.sqrt(x * x + z * z)

		if driven.awake then
			awake += 1
		end
	end

	local average: number = 0
	if count > 0 then
		average = moved / count
	end

	if group.roam and awake > 0 and average < MOVED then
		table.insert(problems, `{group.name}'s NPCs moved {average} studs on average, under {MOVED}`)
	end

	return string.format("%d NPCs, %d awake, moved %.2f studs on average", count, awake, average)
end

-- A sleeper group's line: how many Tread made of the group's count, every one of which it must
local function sleepersLaid(group: Group, made: Made, problems: { string }): string
	local laid: number = 0
	for _, entry: Laid in made.sleepers do
		if entry.group == group.name then
			laid += 1
		end
	end

	if laid < group.count then
		table.insert(problems, `{group.name} made {laid} of its {group.count} sleepers`)
	end

	return `{laid} sleepers made of {group.count}`
end

--[[
    Whether every group drove: each bot heard its OwnerState and sent,
    held or lost its Moves, a roaming group's bots or awake NPCs moved on
    average, and every sleeper asked for was made. Each prints a line
--]]

function Drove.drove(label: string, scenario: Scenario, made: Made, problems: { string })
	for _, group: Group in scenario.groups do
		local line: string = ""
		if group.kind == "npc" then
			line = npcsDrove(group, made, problems)
		elseif group.kind == "sleeper" then
			line = sleepersLaid(group, made, problems)
		else
			line = botsDrove(group, made, problems, scenario.stall ~= nil)
		end

		print(`{label} group {group.name}: {line}`)
	end
end

return Drove
