--[[
    `lune run tests` runs every case under tests/Cases in PARTS child processes,
    `tests 1` in this one, `tests <text>` only those whose path holds the text,
    and `tests --part <i> <n>` a child's share, every nth case from the ith
--]]

--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")

local CASES: string = "tests/Cases"
local CASE_FILE: string = "%.luau$"
local CASE_LIMIT: number = 240 -- Real seconds a case may take before it fails as unfinished
local FAILED: number = 1 -- The exit code of every run that doesn't pass
local PASSED: number = 0
local PARTS: number = 6 -- Child processes a whole run is split over
local PART: string = "--part"
local ONE_PROCESS: string = "1"
local FAILED_LINE: string = `Failed {CASES}/.*%S` -- A failing child's output from its case's line to the end
local COUNT_LINE: string = "(%d+) cases passed%s*$" -- The last line of a child that passed
local ERROR_TAIL: number = 2000 -- Characters shown of the error output of a child that named no case

local Paths: { string } = {}

--[[
    Collects every case file under a directory, its folders included
--]]

local function collect(directory: string)
	for _, name: string in fs.readDir(directory) do
		local path: string = `{directory}/{name}`

		if fs.isDir(path) then
			collect(path)
		elseif string.match(name, CASE_FILE) then
			table.insert(Paths, path)
		end
	end
end

--[[
    Runs one case to the case contract: it fails when its require errors,
    when it returns no function, when it throws or never finishes, or when
    its first return is anything but true
--]]

local function run(path: string): (boolean, string | nil)
	-- In an init.luau, ./ is the folder's parent, the repo root the runner runs from
	local module: string = (string.gsub(path, CASE_FILE, ""))
	local loaded: boolean, case: any = pcall(require :: any, `./{module}`)
	if not loaded then
		return false, `its require failed: {case}`
	end

	if type(case) ~= "function" then
		return false, `it returned a {type(case)}, not a function`
	end

	-- A case runs on a thread of its own, so the deadline below ends one that never finishes
	local finished: boolean = false
	local ran: boolean, passed: any, reason: any = false, nil, nil
	task.spawn(function ()
		ran, passed, reason = pcall(case)
		finished = true
	end)

	local deadline: number = os.clock() + CASE_LIMIT
	while not finished and os.clock() < deadline do
		task.wait()
	end

	if not finished then
		return false, `it had not finished after {CASE_LIMIT} s`
	end

	if not ran then
		return false, `it threw: {passed}`
	end

	if passed ~= true then
		if reason == nil then
			return false, `it returned {passed} with no reason`
		end

		return false, `{reason}`
	end

	return true, nil
end

--[[
    Prints what the children failed on, or the count when every one passed.
    The counts must add up to the cases found, so none is dropped unseen
--]]

local function report(failures: { string }, total: number)
	if #failures > 0 then
		-- Each starts `Failed <path>` or `Part <i>`, so this puts the first path on top and the parts last
		table.sort(failures)
		print(table.concat(failures, "\n"))
		process.exit(FAILED)
	end

	if total ~= #Paths then
		print(`The children ran {total} cases and {#Paths} were found`)
		process.exit(FAILED)
	end

	print(`{total} cases passed`)
end

--[[
    Splits every case over PARTS children, each running this script on its
    own share, and reports once the last of them has ended. The only time
    limit is the one each child holds its cases to
--]]

local function split()
	local failures: { string } = {}
	local total: number, ended: number = 0, 0

	for part: number = 1, PARTS do
		task.spawn(function ()
			local share: { string } = { "run", "tests", PART, tostring(part), tostring(PARTS) }
			-- exec throws when the program can't start, and an uncaught throw would end the run with no report
			local started: boolean, result: any = pcall(process.exec :: any, "lune", share)

			if not started then
				table.insert(failures, `Part {part} of {PARTS} never started: {result}`)
			elseif result.ok then
				total += tonumber(string.match(result.stdout, COUNT_LINE) or "0") :: number
			else
				local tail: string = string.sub(result.stderr, -ERROR_TAIL)
				local unnamed: string = `Part {part} of {PARTS} exited {result.code} and named no case: {tail}`
				table.insert(failures, string.match(result.stdout, FAILED_LINE) or unnamed)
			end

			ended += 1
			if ended == PARTS then
				report(failures, total)
			end
		end)
	end
end

collect(CASES)
table.sort(Paths)

local choice: string? = process.args[1]
if not choice then
	return split()
end

local Chosen: { string } = {}

if choice == ONE_PROCESS then
	Chosen = Paths
elseif choice == PART then
	local part: number?, parts: number? = tonumber(process.args[2]), tonumber(process.args[3])
	assert(part and parts and part >= 1 and part <= parts, `{PART} takes a part's number, then how many parts`)

	for index: number = part, #Paths, parts do
		table.insert(Chosen, Paths[index])
	end
else
	for _, path: string in Paths do
		if string.find(path, choice, 1, true) then
			table.insert(Chosen, path)
		end
	end

	if #Chosen == 0 then
		print(`No case matches {choice}`)
		process.exit(FAILED)
	end
end

for _, path: string in Chosen do
	local passed: boolean, reason: string? = run(path)

	if not passed then
		print(`Failed {path}: {reason}`)
		process.exit(FAILED)
	end
end

print(`{#Chosen} cases passed`)

-- Ends the run even while a Heartbeat a case left connected keeps a thread waiting
process.exit(PASSED)
