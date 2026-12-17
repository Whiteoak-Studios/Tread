--[[
    Wiring and its VerdictMemory check load in the dev harness: the check's
    judgment over a working memory, a pair always sent and one never sent,
    a throw while memory is on, and the scenario refused with no content
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local VERDICT_MEMORY: string = "dev/Server/VerdictMemory.luau"
local WIRING: string = "dev/Server/Scenarios/Wiring.luau"
local WAIT_FOR: string = "dev/Server/Functions/WaitFor.luau"
local BEAT: number = 1 / 60 -- Seconds the stand-in clock moves at each Heartbeat
local LINE: any = roblox.Vector3.new(5, 1010.5, 0) -- Where the case's occluders block, between its viewer and target
local ASIDE: any = roblox.Vector3.new(0, 0, 60) -- The config's, from the line to where the moved occluder waits
local OCCLUDER: any = roblox.Vector3.new(1, 30, 30) -- The config's occluder size
local CLOSE: number = 1e-3 -- Studs a float's rounding may leave
local FAILED_BEFORE: number = 3 -- Fail-opens the stand-in counts before the moved occluder's hold, then five more
local FAILED_AFTER: number = 8
local THREW: string = "the counts stand-in threw"
local NO_OCCLUDERS: string =
	"Workspace.TestContent.CityBlock.Occluders is missing, so no occluder this places would count"
local NO_CONTENT: string =
	"Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"

-- What the occluder folder holds at each change over a check: the first occluder, then none, the moved one, the
-- second beside it, and the moved one alone
local LISTS: string = "WiringOccluder||WiringMovedOccluder|WiringMovedOccluder,WiringMemoryOccluder|WiringMovedOccluder"

-- The clauses the old file closes its unproven problems with
local ADDED: string = "so its answer was cast afresh and DescendantAdded is unproven"
local REMOVING: string = "so its answer was cast afresh and DescendantRemoving is unproven"
local WITHOUT: string = "so the target may have been sent without memory and DescendantAdded is unproven"

-- What the old file's logic gives a pair always sent while nothing is kept and anti-ESP fails open, in order, with
-- the dev game's hold, rates and waits
local ALWAYS: { string } = {
	"the target behind the occluder was sent to the viewer",
	"with verdict memory on no answer was kept within 10 s, so DescendantAdded is unproven",
	`anti-ESP failed open 5 times on the server while the target was held sent, {WITHOUT}`,
	"with verdict memory on the target was still sent behind an occluder after 10 s",
	"with the target hidden no answer was kept within 10 s, so DescendantRemoving is unproven",
	`the target was sent within 0.30 s of both occluders moving off its line, {REMOVING}`,
}

-- And a pair never sent while memory keeps answers
local NEVER: { string } = {
	"with the occluder gone the target was not sent to the viewer within 10 s",
	`the target was hidden within 2 s of an occluder moved onto its line, {ADDED}`,
	"with verdict memory on the target was not sent within 10 s of the occluder going",
}

-- One run's stand-in world: the clock, anti-ESP's memory and counts, and what the relay answers
type World = {
	now: number,
	sent: string, -- "model" answers as a memory that keeps each answer until the occluder list changes would
	found: boolean, -- Whether memory was on before the check
	memory: boolean,
	keeps: boolean,
	kept: number,
	boxRays: number,
	reads: { { number } },
	uses: { boolean },
	counts: { number },
	throws: boolean,
	cached: boolean?,
	listed: string,
	lists: { string }, -- The occluder folder's children at each change, by name
	answer: boolean,
}

-- What one check gave
type Result = { problems: { string }, hidden: boolean, shown: boolean, memory: string, made: any }

--[[
    A world whose memory starts as found, answering as sent says
--]]

local function newWorld(sent: string, found: boolean, keeps: boolean, counts: { number }, throws: boolean): World
	local world: World = {
		now = 0,
		sent = sent,
		found = found,
		memory = found,
		keeps = keeps,
		kept = 0,
		boxRays = 0,
		reads = {},
		uses = {},
		counts = counts,
		throws = throws,
		cached = nil,
		listed = "",
		lists = {},
		answer = false,
	}

	return world
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local packages: any = replicated.Packages
	local printed: { string } = {}

	local testContent: any = roblox.Instance.new("Folder")
	testContent.Name = "TestContent"
	local cityBlock: any = roblox.Instance.new("Folder")
	cityBlock.Name = "CityBlock"
	cityBlock.Parent = testContent
	local occluders: any = roblox.Instance.new("Folder")
	occluders.Name = "Occluders"
	occluders.Parent = cityBlock
	testContent.Parent = dataModel:GetService("Workspace")

	local world: World = newWorld("model", false, true, {}, false)

	-- A Heartbeat: the clock moves, and the relay's answer is the line's, or with memory on the one kept from the
	-- last change to the occluder list
	local function beat()
		world.now += BEAT

		local names: { string } = {}
		local blocked: boolean = false
		for _, child: any in occluders:GetChildren() do
			table.insert(names, child.Name)
			blocked = blocked or (child.CFrame.Position - LINE).Magnitude < 1
		end

		local listed: string = table.concat(names, ",")
		local changed: boolean = listed ~= world.listed
		world.listed = listed
		if changed then
			table.insert(world.lists, listed)
		end

		local fresh: boolean = not blocked
		if world.memory then
			if changed or world.cached == nil then
				world.cached = fresh
			end

			fresh = world.cached == true
			if world.keeps then
				world.kept += 1
				world.boxRays += 2
			end
		else
			world.cached = nil
		end

		world.answer = world.sent == "always" or (world.sent == "model" and fresh)
	end

	local antiEsp: { [string]: any } = {
		memoryOn = function (): boolean
			return world.found
		end,

		useMemory = function (on: boolean)
			table.insert(world.uses, on)
			world.memory = on
		end,

		memory = function (): (number, number)
			table.insert(world.reads, { world.kept, world.boxRays })

			return world.kept, world.boxRays
		end,

		counts = function (): (number, number, number)
			if world.throws then
				error(THREW, 0)
			end

			return 0, 0, table.remove(world.counts, 1) or 0
		end,
	}

	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,
	}

	local stands: { [any]: any } = {
		[packages.Tread] = {},
		[packages.Tread.Server.AntiEsp] = antiEsp,
		[packages.Tread.Server.Relay] = {},
		[packages.Tread.Server.Spectate] = {},
		[server.Config.Tread] = { antiEsp = { hold = 1, visibleRate = 2 } }, -- The dev game's
		[replicated.Shared.Dev.Config] = { rates = { simulation = 20, relay = 20 } },

		[server.Game] = {
			get = function (): any
				return handle
			end,
		},
	}

	local files: { [any]: string } = {
		[server.VerdictMemory] = VERDICT_MEMORY,
		[server.Scenarios.Wiring] = WIRING,
		[server.Functions.WaitFor] = WAIT_FOR,
	}

	local scope: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,

		os = {
			clock = function (): number
				return world.now
			end,
		},

		game = {
			GetService = function (_: any, name: string): any
				if name == "RunService" then
					return { Heartbeat = { Wait = beat } }
				end

				return dataModel:GetService(name)
			end,
		},
	}

	local load: (target: any) -> any = Kit.loader(dataModel, files, stands, loaded.require, scope)
	local VerdictMemory: any = load(server.VerdictMemory)

	-- Runs the check in a world from its first occluder on the line, in an occluder folder holding nothing else
	local function check(run: World): Result
		for _, child: any in occluders:GetChildren() do
			child:Destroy()
		end

		world = run
		local occluder: any = VerdictMemory.place("WiringOccluder", LINE)
		local made: { parts: { any }, memory: boolean? } = { parts = {}, memory = nil }
		local problems: { string } = {}
		local sent: () -> boolean = function (): boolean
			return world.answer
		end

		beat()
		local hidden: boolean, shown: boolean, memory: string =
			VerdictMemory.check(sent, occluder, LINE, made, problems)

		return { problems = problems, hidden = hidden, shown = shown, memory = memory, made = made }
	end

	-- The memory's account the old file gives, its counts what the stand-in's read moved by over the check
	local function account(flags: string): string
		local first: { number }, last: { number } = world.reads[1], world.reads[#world.reads]

		return `with memory {flags}, {last[1] - first[1]} kept answers and {last[2] - first[2]} box rays`
	end

	-- 1) A memory that keeps each answer until a change is heard passes every check, and leaves memory as found
	local held: Result = check(newWorld("model", false, true, {}, false))
	local moved: any = held.made.parts[1]
	local flags: string = "served true, hidden true, kept hidden true and shown true"

	if #held.problems > 0 or not held.hidden or not held.shown or held.memory ~= account(flags) then
		return false,
			`A working memory gave {held.hidden}, {held.shown}, {held.memory}: {table.concat(held.problems, "; ")}`
	elseif world.kept == 0 or #world.uses ~= 2 or world.uses[1] ~= true or world.uses[2] ~= false then
		return false, `A working memory kept {world.kept} answers, and memory found off was turned {#world.uses} times`
	elseif held.made.memory ~= nil or #held.made.parts ~= 2 or table.concat(world.lists, "|") ~= LISTS then
		return false, `The check's record held {#held.made.parts} parts, its occluders {table.concat(world.lists, "|")}`
	elseif moved ~= occluders:FindFirstChild("WiringMovedOccluder") then
		return false, "The check's record holds another part first, not its moved occluder"
	elseif (moved.CFrame.Position - (LINE + ASIDE)).Magnitude > CLOSE then
		return false, `The check left the moved occluder at {moved.CFrame.Position}, not aside from the line`
	elseif
		(moved.Size - OCCLUDER).Magnitude > CLOSE
		or moved.CanCollide
		or not moved.CanQuery
		or not moved.Anchored
	then
		return false,
			`The moved occluder was {moved.Size}, not an anchored, queried {OCCLUDER} that collides with nothing`
	end

	-- 2) A pair always sent, with nothing kept and anti-ESP failing open, fails every check that needs it hidden
	local always: Result = check(newWorld("always", false, false, { FAILED_BEFORE, FAILED_AFTER }, false))
	local alwaysFlags: string = "served true, hidden false, kept hidden false and shown true"

	if always.hidden or not always.shown or always.memory ~= account(alwaysFlags) then
		return false, `A pair always sent gave {always.hidden}, {always.shown}, {always.memory}`
	elseif table.concat(always.problems, "\n") ~= table.concat(ALWAYS, "\n") then
		return false, `A pair always sent gave {table.concat(always.problems, "; ")}`
	end

	-- 3) A pair never sent fails every check that needs it sent, and memory found on is left on
	local never: Result = check(newWorld("never", true, true, {}, false))
	local neverFlags: string = "served false, hidden true, kept hidden true and shown false"

	if not never.hidden or never.shown or never.memory ~= account(neverFlags) then
		return false, `A pair never sent gave {never.hidden}, {never.shown}, {never.memory}`
	elseif table.concat(never.problems, "\n") ~= table.concat(NEVER, "\n") then
		return false, `A pair never sent gave {table.concat(never.problems, "; ")}`
	elseif #world.uses ~= 2 or world.uses[1] ~= true or world.uses[2] ~= true then
		return false, `Memory found on was turned {#world.uses} times, not on and then back on`
	end

	-- 4) A throw while memory is on leaves the record holding memory as found, for the clean-up to put back
	for _, child: any in occluders:GetChildren() do
		child:Destroy()
	end

	world = newWorld("model", false, true, {}, true)
	local record: { parts: { any }, memory: boolean? } = { parts = {}, memory = nil }
	local first: any = VerdictMemory.place("WiringOccluder", LINE)
	local ran: boolean, failure: any = pcall(VerdictMemory.check, function (): boolean
		return world.answer
	end, first, LINE, record, {})

	if ran or failure ~= THREW or #world.uses ~= 1 or world.uses[1] ~= true then
		return false, `A throw while memory was on gave {ran}, {failure}, with memory turned {#world.uses} times`
	elseif record.memory ~= false or #record.parts ~= 1 then
		return false, `A throw while memory was on left the record's memory {record.memory} and {#record.parts} parts`
	end

	-- 5) An occluder can't be placed with no occluder folder, and the scenario refuses a place with no test content
	occluders.Parent = nil
	local placed: boolean, refusal: any = pcall(VerdictMemory.place, "WiringOccluder", LINE)
	if placed or not string.find(tostring(refusal), NO_OCCLUDERS, 1, true) then
		return false, `Placing with no occluder folder gave {placed}, {refusal}`
	end

	testContent.Parent = nil
	local Wiring: any = load(server.Scenarios.Wiring)
	local passed: boolean, report: string? = Wiring()

	if passed or report ~= NO_CONTENT or #printed > 0 then
		return false, `With no test content Wiring gave {passed}, {report}, and printed {#printed} lines`
	end

	return true, nil
end
