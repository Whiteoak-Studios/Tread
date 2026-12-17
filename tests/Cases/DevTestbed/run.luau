--[[
    Testbed.run lays a staff scenario's floor, runs its checks, takes away
    what it made and prints its figures by name, its verdict a pass, the
    checks' problem, their throw, or a floor it couldn't lay
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local TESTBED: string = "dev/Server/Scenarios/Staff/Testbed/init.luau"
local NAME: string = "Case"
local CENTER: any = roblox.Vector3.new(0, 10, 0)
local RATES: { simulation: number, relay: number } = { simulation = 60, relay = 20 }
local NO_CONTENT: string =
	"its floor could not be laid: Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"

-- What one run gave back and printed
type Verdict = { passed: boolean, report: string?, printed: string? }

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local module: any = server.Scenarios.Staff.Testbed
	local printed: { string } = {}

	-- The dev game, its handle holding no target, and the fleet holding no bot stand in, since a run reads them only
	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,
	}

	local stands: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				return handle, { rates = RATES }, {}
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

	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local Testbed: any = Kit.loader(dataModel, { [module] = TESTBED }, stands, loaded.require, globals)(module)

	-- A run of checks, with what it gave back and the line it printed, if any
	local function run(checks: (testbed: any, problems: { string }, figures: { string }) -> ()): Verdict
		local before: number = #printed
		local passed: boolean, report: string? = Testbed.run(NAME, CENTER, checks)

		return { passed = passed, report = report, printed = #printed > before and printed[#printed] or nil }
	end

	-- 1) With no test content the floor can't be laid, so the checks never run and nothing prints
	local reached: boolean = false
	local refused: Verdict = run(function ()
		reached = true
	end)

	if refused.passed or refused.report ~= NO_CONTENT or reached or refused.printed then
		return false, `With no test content run gave {refused.passed}, {refused.report}, printed {refused.printed}`
	end

	local testContent: any = roblox.Instance.new("Folder")
	testContent.Name = "TestContent"
	testContent.Parent = dataModel:GetService("Workspace")

	-- 2) Checks that pass: their floor stands while they run, what they own is taken away, and their figures print
	local floored: boolean = false
	local torn: number = 0
	local passing: Verdict = run(function (testbed: any, _: { string }, figures: { string })
		local folder: any = testContent:FindFirstChild(NAME)
		floored = folder ~= nil and folder:FindFirstChild("Floor") ~= nil

		testbed:own(function ()
			torn += 1
		end)

		table.insert(figures, "the first figure")
		table.insert(figures, "the second")
	end)

	local line: string = "the first figure; the second"
	if not passing.passed or passing.report ~= line or passing.printed ~= `{NAME}: {line}` then
		return false, `Passing checks gave {passing.passed}, {passing.report}, printed {passing.printed}`
	elseif not floored or torn ~= 1 or testContent:FindFirstChild(NAME) then
		return false, `Passing checks found the floor {floored}, a teardown ran {torn} times, and the folder stayed`
	end

	-- 3) Checks that find a problem fail with it, and still print their figures
	local finding: Verdict = run(function (_: any, problems: { string }, figures: { string })
		table.insert(figures, "a figure")
		table.insert(problems, "a problem")
	end)

	if finding.passed or finding.report ~= "a problem" or finding.printed ~= `{NAME}: a figure` then
		return false, `Checks with a problem gave {finding.passed}, {finding.report}, printed {finding.printed}`
	elseif testContent:FindFirstChild(NAME) then
		return false, "Checks with a problem left their folder behind"
	end

	-- 4) Checks that throw fail naming the throw, after any problem they found, and still print their figures
	local throwing: Verdict = run(function (_: any, problems: { string }, figures: { string })
		table.insert(figures, "a figure")
		table.insert(problems, "a problem")
		error("a throw", 0)
	end)

	if throwing.passed or throwing.report ~= "a problem; the checks threw: a throw" then
		return false, `Checks that threw gave {throwing.passed}, {throwing.report}`
	elseif throwing.printed ~= `{NAME}: a figure` or testContent:FindFirstChild(NAME) then
		return false, `Checks that threw printed {throwing.printed}, or left their folder behind`
	end

	return true, nil
end
