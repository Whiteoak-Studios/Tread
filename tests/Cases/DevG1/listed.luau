--[[
    G1Walks is listed last at its minutes, first in the gates queue and out
    of Run all's, its module gives a scenario's function, its config is whole
    and in range, and its first line's claims of what runs native hold
--]]

--!strict
local fs = require("@lune/fs")

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local NAME: string = "G1Walks"
local MINUTES: number = 2 -- About how long it runs
local SCENARIO: string = "dev/Server/Scenarios/G1Walks.luau"
local STEP: string = "src/Step" -- Every module the step's own requires reach, Public.luau aside
local PUBLIC: string = "Public.luau" -- The public state's module, which no step module requires
local PUBLIC_REQUIRE: string = "%.Public%)" -- A require of it, from its folder or a sibling
local NATIVE: string = "\n%-%-!native%s" -- The directive on a line of its own under the header
local MODULE_FILE: string = "%.luau$"
local RULES: string = "dev/Shared/Config.luau" -- The dev shared table, whose rules run inside the step

-- Why the config is not whole and in range, or nil
local function refusal(config: any): string?
	for _, key: string in { "seed", "walks", "steps", "tries", "settle" } do
		local value: any = config[key]
		if type(value) ~= "number" or value % 1 ~= 0 or (key ~= "seed" and not (value >= 1)) then
			return `{key} is {value}, not a whole number{key ~= "seed" and " from 1" or ""}`
		end
	end

	for _, key: string in { "lift", "clearance" } do
		local value: any = config[key]
		if type(value) ~= "number" or not (value >= 0 and value < math.huge) then
			return `{key} is {value}, not a finite number from 0`
		end
	end

	if type(config.sea) ~= "number" or config.sea - config.sea ~= 0 then
		return `sea is {config.sea}, not a finite number`
	end

	for _, key: string in { "sink", "slice", "deadline" } do
		local value: any = config[key]
		if type(value) ~= "number" or not (value > 0 and value < math.huge) then
			return `{key} is {value}, not a finite number above 0`
		end
	end

	local chances: any = config.chances
	if type(chances) ~= "table" then
		return "it has no chances"
	end

	for _, key: string in { "turn", "sprint", "crouch", "jump", "idle" } do
		local value: any = chances[key]
		if type(value) ~= "number" or not (value >= 0 and value <= 1) then
			return `chances.{key} is {value}, not a chance from 0 to 1`
		end
	end

	local lines: any = config.lines
	if type(lines) ~= "table" or type(lines.average) ~= "number" or type(lines.p99) ~= "number" then
		return "its lines give no average and p99"
	elseif not (lines.average > 0 and lines.p99 > 0) then
		return `its lines give an average of {lines.average} and a p99 of {lines.p99}, not each above 0`
	end

	return nil
end

-- Every .luau file under a folder, those in its folders at every depth included, each by its path
local function luauFiles(directory: string, found: { string }): { string }
	for _, entry: string in fs.readDir(directory) do
		local path: string = `{directory}/{entry}`
		if fs.isDir(path) then
			luauFiles(path, found)
		elseif string.match(entry, MODULE_FILE) then
			table.insert(found, path)
		end
	end

	return found
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local shared: any = dataModel:GetService("ReplicatedStorage").Shared
	local LiveRuns: any = loaded.require(shared.Dev.LiveRuns)

	-- 1) Listed last at its minutes, the gates queue's first name so it runs before any bot load, and out of Run
	-- all's queue
	local last: any = LiveRuns.runs[#LiveRuns.runs]
	if last.name ~= NAME or last.minutes ~= MINUTES then
		return false, `The panel lists {last.name} at {last.minutes} minutes last, not {NAME} at {MINUTES}`
	elseif LiveRuns.gates[1] ~= NAME then
		return false, `The gates queue starts with {LiveRuns.gates[1]}, not {NAME}`
	elseif table.find(LiveRuns.queue, NAME) then
		return false, `Run all's queue runs {NAME}`
	end

	-- 2) The config, whole and in range
	local refused: string? = refusal(loaded.require(server.Config.G1Walks))
	if refused then
		return false, `G1Walks' config {refused}`
	end

	-- 3) The module gives a scenario's function, with the calibration, the fleet and the dev shared table standing in,
	-- since only a run reads them
	local files: { [any]: string } = { [server.Scenarios[NAME]] = SCENARIO }
	local stands: { [any]: any } = { [server.Calibration] = {}, [server.Bots.Fleet] = {}, [shared.Dev.Config] = {} }
	local scenario: any = Kit.loader(dataModel, files, stands, loaded.require)(server.Scenarios[NAME])
	if type(scenario) ~= "function" then
		return false, `{NAME}'s module gives a {type(scenario)}, not a scenario's function`
	end

	-- 4) Every step module but the public state's runs native, and none requires the public state's
	local modules: number = 0
	for _, path: string in luauFiles(STEP, {}) do
		local text: string = fs.readFile(path)
		if path == `{STEP}/{PUBLIC}` then
			continue
		elseif not string.find(text, NATIVE) then
			return false, `{path} runs under the step without --!native, while the first line says every one does`
		elseif string.find(text, PUBLIC_REQUIRE) then
			return false, `{path} requires {PUBLIC}, so the step runs a module that is not native`
		end

		modules += 1
	end

	if modules == 0 then
		return false, `{STEP} holds no step module to check`
	end

	-- 5) The dev rules, which the line says run without it
	if string.find(fs.readFile(RULES), NATIVE) then
		return false, `{RULES} carries --!native, while the first line says the dev rules run without it`
	end

	return true, nil
end
