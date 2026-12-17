--[[
    Downed and its crawl speed load through the dev harness: CrawlSpeed reads
    the rules' crawl for a downed body at rest from the declared starts, and
    Downed runs on Testbed.run, its floor and slab built, up to its first ray
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local DevShared = require("../../Fixtures/DevShared/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local DOWNED: string = "dev/Server/Scenarios/Downed.luau"
local TESTBED: string = "dev/Server/Scenarios/Staff/Testbed/init.luau"
local NAME: string = "Downed"
local RATES: { simulation: number, relay: number } = { simulation = 60, relay = 20 }
local CRAWL: number = 2 -- Studs/s the dev rules cap a downed body at, CRAWL_SPEED in dev/Shared/Config.luau
local CLOSE: number = 1e-4 -- Studs a float's rounding may leave
local STOP: string = "the case stops the checks at the slab's first ray"
local NO_CONTENT: string =
	"its floor could not be laid: Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"

-- Round hull sizes for the stand-in shared table, so the slab's place reads by hand
local STEP: { [string]: number } = { radius = 1, crouched = 3, standing = 5 }

-- A declared field of each kind with a start and without, and what each starts at in the step the rules are handed
local RULES: { { [string]: any } } = {
	{ name = "counted", type = "uint", bits = 4, start = 3 },
	{ name = "flagged", type = "bool" },
	{ name = "plain", type = "uint", bits = 4 },
}

local SERVER: { { [string]: any } } = {
	{ name = "beingRevived", type = "bool", start = false },
	{ name = "marked", type = "bool", start = true },
}

local BLOCK: { [string]: any } = { counted = 3, flagged = false, plain = 0 }
local FIELDS: { [string]: any } = { beingRevived = false, marked = true }

-- A downed body at rest on the ground, which Tread's physics would let do anything but slide
local AT_REST: { [string]: any } = {
	grounded = true,
	mode = "Ground",
	posture = "Downed",
	airTicks = 0,
	groundTicks = 0,
	isNpc = false,
}

local ALLOW: { [string]: any } = { jump = true, sprint = true, crouch = true, stand = true, slide = false }

-- One call of the stand-in rules
type Asked = { step: { [string]: any }, allow: { [string]: any } }

-- What the scenario's folder held when its first ray's filter was made
type Built = { floorAt: any, at: any, size: any, collides: boolean, queried: boolean }

--[[
    The first key of the expected table whose value the actual one doesn't
    hold, or with exact a key the actual one holds that isn't expected, nil
    when there is none
--]]

local function differs(actual: { [string]: any }, expected: { [string]: any }, exact: boolean): string?
	for key: string, value: any in expected do
		if actual[key] ~= value then
			return `{key} was {actual[key]}, not {value}`
		end
	end

	for key: string, value: any in actual do
		if exact and expected[key] == nil then
			return `{key} was {value}, which nothing expects`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local staff: any = loaded.require(server.Config.Staff)
	local CrawlSpeed: any = loaded.require(server.Scenarios.Staff.CrawlSpeed)

	-- 1) Over the dev game's own shared table, the crawl speed is its rules' crawl
	local crawl: number = CrawlSpeed(DevShared.load().shared)
	if crawl ~= CRAWL then
		return false, `CrawlSpeed gave {crawl} studs/s over the dev rules, not their crawl of {CRAWL}`
	end

	-- The dev game, its handle holding no target, and the fleet holding no bot stand in, its rules keeping each call
	local asked: { Asked } = {}
	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,
	}

	local shared: { [string]: any } = {
		rates = RATES,
		step = STEP,
		fields = { rules = RULES, server = SERVER },

		rules = function (step: { [string]: any }, allow: { [string]: any }): number
			table.insert(asked, { step = step, allow = allow })

			return CRAWL
		end,
	}

	local stands: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				return handle, shared, {}
			end,
		},

		[server.Bots.Fleet] = {
			start = function () end,

			entries = function (): { any }
				return {}
			end,

			clear = function (): { string }
				return {}
			end,
		},
	}

	-- Lune has no RaycastParams, and the slab's first ray is where the checks need the engine, so the case stops them
	-- there, keeping what the scenario's folder holds then
	local testContent: any = roblox.Instance.new("Folder")
	testContent.Name = "TestContent"

	local built: Built? = nil
	local printed: { string } = {}
	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,

		RaycastParams = {
			new = function (): any
				local folder: any = testContent:FindFirstChild(NAME)
				local floor: any = folder and folder:FindFirstChild("Floor")
				local ceiling: any = folder and folder:FindFirstChild("Ceiling")

				if floor and ceiling then
					built = {
						floorAt = floor.CFrame.Position,
						at = ceiling.CFrame.Position,
						size = ceiling.Size,
						collides = ceiling.CanCollide,
						queried = ceiling.CanQuery,
					}
				end

				error(STOP, 0)
			end,
		},
	}

	local files: { [any]: string } = { [server.Scenarios.Downed] = DOWNED, [server.Scenarios.Staff.Testbed] = TESTBED }
	local Downed: any = Kit.loader(dataModel, files, stands, loaded.require, globals)(server.Scenarios.Downed)
	if type(Downed) ~= "function" then
		return false, `Downed returned a {type(Downed)}, not the function the Runner calls`
	end

	-- 2) With no test content its floor can't be laid, so its checks never run and nothing prints
	local refused: boolean, why: string? = Downed()
	if refused or why ~= NO_CONTENT or #asked > 0 or #printed > 0 then
		return false,
			`With no test content Downed gave {refused}, {why}, after {#asked} rule calls and {#printed} lines`
	end

	-- 3) With it, the checks run to the slab's first ray, everything goes after, and the name prints with no figure
	testContent.Parent = dataModel:GetService("Workspace")

	local passed: boolean, report: string? = Downed()
	if passed or report ~= `the checks threw: {STOP}` then
		return false, `With test content Downed gave {passed}, {report}`
	elseif #printed ~= 1 or printed[1] ~= `{NAME}: ` then
		return false, `Downed printed {#printed} lines, the last {printed[#printed]}`
	elseif testContent:FindFirstChild(NAME) then
		return false, "Downed left its folder behind"
	end

	-- Its floor's top at its center, and the slab across the lanes' middle, its underside midway from the crouched
	-- hull's top to the standing one's and its near edge the gap past the crawler's hull front
	local downed: any = staff.downed
	local floorAt: any = downed.center - roblox.Vector3.new(0, staff.floor.size.Y / 2, 0)
	local nearZ: number = -(STEP.radius + downed.gap)
	local underside: number = (STEP.crouched + STEP.standing) / 2
	local slabAt: any = downed.center
		+ roblox.Vector3.new(downed.lane / 2, underside + downed.slab.Y / 2, nearZ - downed.slab.Z / 2)

	local made: Built? = built
	if not made then
		return false, "Downed's folder held no floor or no slab at its first ray"
	elseif (made.floorAt - floorAt).Magnitude > CLOSE then
		return false, `Downed's floor stood at {made.floorAt}, not {floorAt}`
	elseif (made.at - slabAt).Magnitude > CLOSE or (made.size - downed.slab).Magnitude > CLOSE then
		return false, `Downed's slab stood {made.size} at {made.at}, not {downed.slab} at {slabAt}`
	elseif not made.collides or not made.queried then
		return false, `Downed's slab collided {made.collides} and was queried {made.queried}, not both`
	end

	-- 4) CrawlSpeed ran once inside the checks, handing the rules a downed body at rest with each field at its start
	if #asked ~= 1 then
		return false, `Downed's checks called the rules {#asked} times before the slab's first ray, not once`
	end

	local step: { [string]: any } = asked[1].step
	local wrong: string? = differs(step, AT_REST, false)
		or differs(step.block, BLOCK, true)
		or differs(step.fields, FIELDS, true)
		or differs(asked[1].allow, ALLOW, true)

	if wrong then
		return false, `CrawlSpeed's step for the rules went wrong: {wrong}`
	elseif step.pressed ~= step.command.pressed or step.command.forward ~= 0 or next(step.held) ~= nil then
		return false, "CrawlSpeed's step held a command not at rest, its own presses, or something held"
	end

	return true, nil
end
