--[[
    ParallelStep's judges, one a probe: its figures turned into the main
    thread's line and one a clone, and every problem found in them
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Builtins = require(ServerScriptService.Server.Parallel.Builtins)
local Figures = require(script.Parent.Figures)
local Queries = require(ServerScriptService.Server.Parallel.Queries)

local PREFIX: string = "ParallelStep" -- What each of the probe's lines begins with
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local TIME: string = "%.3f ms"
local HASH: string = "%08x"
local NONE: string = "none" -- A line's first difference when there is none
local LIST_SEPARATOR: string = ", "
local CLAUSE_SEPARATOR: string = "; "
local LOADS: { string } = Figures.LOADS

type Tally = Queries.Tally
type OverlapTally = Queries.OverlapTally
type Result = Builtins.Result
type Check = Figures.Check
type Loads = Figures.Loads
type Cast = Figures.Cast
type Casts = Figures.Casts
type Arm = Figures.Arm
type Overlaps = Figures.Overlaps
type Battery = Figures.Battery
type Figures = Figures.Figures

local Judges = {}

-- Seconds written as milliseconds to the thousandth
local function milliseconds(seconds: number): string
	return string.format(TIME, seconds * MILLISECONDS)
end

--[[
    A problem naming the clones of the probe that gave no answer within the
    wait, and nil when every one did
--]]

local function silence(probe: string, figures: Figures, answered: (worker: number) -> boolean): string?
	local silent: { string } = {}
	for worker: number = 1, figures.workers do
		if not answered(worker) then
			table.insert(silent, `{worker}`)
		end
	end

	if #silent == 0 then
		return nil
	end

	local noun: string = #silent == 1 and "clone" or "clones"

	return `{probe}: no answer from {noun} {table.concat(silent, LIST_SEPARATOR)} within {figures.wait} s`
end

--[[
    P9's lines and problems: each clone's loads, then its answer to the
    include list check
--]]

function Judges.loads(figures: Figures, loads: Loads, lines: { string }, problems: { string })
	for worker: number = 1, figures.workers do
		local read: { [string]: unknown } = loads.loads[worker] or {}
		local clauses: { string } = {}
		local failed: { string } = {}

		for _, attribute: string in LOADS do
			local value: unknown = read[attribute]
			if value == true then
				table.insert(clauses, `{attribute} ok`)
				continue
			end

			local said: string = type(value) == "string" and `failed: {value}` or "never set"
			table.insert(clauses, `{attribute} {said}`)
			table.insert(failed, `{attribute} {said}`)
		end

		if #failed > 0 then
			table.insert(problems, `P9 clone {worker}: {table.concat(failed, CLAUSE_SEPARATOR)}`)
		end

		local check: Check? = loads.checks[worker]
		local failure: string? = loads.failures[worker]
		local answer: string = `no answer to the check within {figures.wait} s`

		if check then
			local counts: string = `{check.own} in its own list against {check.received} sent`
			answer = `include list the same, {counts}`

			if not check.same then
				answer = `include list differs, {counts}`
				table.insert(problems, `P9 clone {worker}: its include list differs, {counts}`)
			end
		elseif failure then
			answer = `check failed: {failure}`
			table.insert(problems, `P9 clone {worker}: its check failed: {failure}`)
		end

		table.insert(lines, `{PREFIX} P9 clone {worker}: {table.concat(clauses, LIST_SEPARATOR)}; {answer}`)
	end

	local silent: string? = silence("P9", figures, function (worker: number): boolean
		return loads.checks[worker] ~= nil or loads.failures[worker] ~= nil
	end)

	if silent then
		table.insert(problems, silent)
	end
end

--[[
    P2's lines and problems: the main thread's plan and hits, then each
    clone's results against them
--]]

function Judges.casts(figures: Figures, casts: Casts, lines: { string }, problems: { string })
	local hits: { string } = {}
	for _, tally: Tally in casts.tallies do
		table.insert(hits, `{tally.kind} {tally.hits} of {tally.queries}`)

		if tally.hits == 0 then
			table.insert(problems, `P2 main: {tally.kind} hit nothing in {tally.queries} queries`)
		end
	end

	local planned: string = `{casts.slots} slots of {casts.parts} parts, plan hash {string.format(HASH, casts.hash)}`
	local head: string = `{PREFIX} P2 main: {planned}, cast {milliseconds(casts.seconds)}`
	table.insert(lines, `{head}; hits {table.concat(hits, LIST_SEPARATOR)}`)

	for worker: number = 1, figures.workers do
		local cast: Cast? = casts.casts[worker]
		local failure: string? = casts.failures[worker]

		if not cast then
			local said: string = `no answer within {figures.wait} s`
			if failure then
				said = `failed: {failure}`
				table.insert(problems, `P2 clone {worker}: failed: {failure}`)
			end

			table.insert(lines, `{PREFIX} P2 clone {worker}: {said}`)
			continue
		end

		local hash: string = string.format(HASH, cast.hash)
		if cast.hash ~= casts.hash then
			local against: string = `against the main thread's {string.format(HASH, casts.hash)}`
			table.insert(problems, `P2 clone {worker}: plan hash {hash} {against}`)
		end

		local kinds: { string } = {}
		local first: string = NONE
		for _, tally: Tally in cast.tallies do
			local differed: string = `{tally.differing} differing, {tally.signOnly} sign only`
			local counted: string = `{tally.queries} queries, {differed}, {tally.missing} missing, {tally.hits} hits`
			table.insert(kinds, `{tally.kind} {counted}`)

			local found: string? = tally.first
			if found and first == NONE then
				first = `{tally.kind} {found}`
			end

			if tally.differing > 0 then
				local share: string = `{tally.differing} of {tally.queries} queries differing`
				local split: string = `{tally.signOnly} sign only, {tally.missing} missing`
				table.insert(problems, `P2 clone {worker}: {tally.kind} has {share}, {split}, first {found}`)
			end
		end

		local timed: string =
			`cast {milliseconds(cast.seconds)} against the main thread's {milliseconds(casts.seconds)}`
		local clauses: { string } =
			{ `plan hash {hash}`, table.concat(kinds, CLAUSE_SEPARATOR), `first difference {first}`, timed }
		table.insert(lines, `{PREFIX} P2 clone {worker}: {table.concat(clauses, CLAUSE_SEPARATOR)}`)
	end

	local silent: string? = silence("P2", figures, function (worker: number): boolean
		return casts.casts[worker] ~= nil or casts.failures[worker] ~= nil
	end)

	if silent then
		table.insert(problems, silent)
	end
end

--[[
    P7's lines and problems: the main thread's boxes, then each clone's
    arms against them
--]]

function Judges.overlaps(figures: Figures, overlaps: Overlaps, lines: { string }, problems: { string })
	table.insert(lines, `{PREFIX} P7 main: {overlaps.boxes} boxes, {overlaps.overlapping} overlapping`)

	if overlaps.overlapping == 0 then
		table.insert(problems, `P7 main: none of its {overlaps.boxes} boxes overlaps`)
	elseif overlaps.overlapping >= overlaps.boxes then
		table.insert(problems, `P7 main: every one of its {overlaps.boxes} boxes overlaps`)
	end

	for worker: number = 1, figures.workers do
		local clauses: { string } = {}

		for _, arm: Arm in overlaps.arms do
			local tally: OverlapTally? = arm.tallies[worker]
			local failure: string? = arm.failures[worker]

			if tally then
				local first: string = tally.first or NONE
				local counts: string = `{tally.boxes} boxes, {tally.differing} differing`
				local rest: string = `{tally.overlapping} overlapping, {tally.missing} missing`
				table.insert(clauses, `{arm.name} {counts}, {rest}, first difference {first}`)

				if tally.differing > 0 then
					local counted: string = `{tally.differing} of {tally.boxes} boxes answered differently`
					local named: string = `P7 clone {worker} {arm.name}`
					table.insert(problems, `{named}: {counted}, {tally.missing} missing, first {first}`)
				end
			elseif failure then
				table.insert(clauses, `{arm.name} failed: {failure}`)
				table.insert(problems, `P7 clone {worker} {arm.name}: failed: {failure}`)
			else
				table.insert(clauses, `{arm.name} no answer within {figures.wait} s`)
			end
		end

		table.insert(lines, `{PREFIX} P7 clone {worker}: {table.concat(clauses, CLAUSE_SEPARATOR)}`)
	end

	for _, arm: Arm in overlaps.arms do
		local silent: string? = silence(`P7 {arm.name}`, figures, function (worker: number): boolean
			return arm.tallies[worker] ~= nil or arm.failures[worker] ~= nil
		end)

		if silent then
			table.insert(problems, silent)
		end
	end
end

--[[
    P3's lines and problems: the main thread's battery, then each clone's
    section by section against it
--]]

function Judges.battery(figures: Figures, battery: Battery, lines: { string }, problems: { string })
	local main: Result = battery.main
	local ran: string = `{#main.sections} sections, {main.values} values, hash {string.format(HASH, main.hash)}`
	table.insert(lines, `{PREFIX} P3 main: {ran}, timing loop {string.format(TIME, main.loopMs)}`)

	for worker: number = 1, figures.workers do
		local result: Result? = battery.results[worker]
		local failure: string? = battery.failures[worker]

		if not result then
			local said: string = `no answer within {figures.wait} s`
			if failure then
				said = `failed: {failure}`
				table.insert(problems, `P3 clone {worker}: failed: {failure}`)
			end

			table.insert(lines, `{PREFIX} P3 clone {worker}: {said}`)
			continue
		end

		local differences: { string } = Builtins.differences(main, result)
		local matched: string = "every section matches"
		if #differences > 0 then
			matched = `{#differences} differences: {table.concat(differences, CLAUSE_SEPARATOR)}`
			table.insert(problems, `P3 clone {worker}: {table.concat(differences, CLAUSE_SEPARATOR)}`)
		end

		local loop: string = `timing loop {string.format(TIME, result.loopMs)}`
		local timed: string = `{loop} against the main thread's {string.format(TIME, main.loopMs)}`
		table.insert(lines, `{PREFIX} P3 clone {worker}: {#result.sections} sections, {matched}; {timed}`)
	end

	local silent: string? = silence("P3", figures, function (worker: number): boolean
		return battery.results[worker] ~= nil or battery.failures[worker] ~= nil
	end)

	if silent then
		table.insert(problems, silent)
	end
end

return Judges
