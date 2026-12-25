--[[
    `lune run compare <old1> <new1> <new2> <old2>` judges a new build against
    an old one from four sessions' saved texts, and `lune run compare <file>`
    prints one text's figures by seed
--]]

--!strict
local fs = require("@lune/fs")
local process = require("@lune/process")

local Judge = require("./compare/Judge")
local Read = require("./compare/Read")

local NAMES: { string } = { "old 1", "new 1", "new 2", "old 2" } -- The files of a comparison, in the order given
local USAGE: string = "Pass <old1> <new1> <new2> <old2> to compare two builds, or one <file> to print its figures"
local FAILED: number = 1 -- The exit code a bad call or a bad text gives
local SHARE: string = Read.SHARE -- The one figure that prints in percent
local PERCENT: number = 100
local WIDE: number = 1000 -- From here a value prints whole
local NONE: string = "-" -- What a figure some session or seed lacks prints
local GAP: string = "  " -- Between two columns

--[[
    Prints why the run failed and ends it with the failing exit code
--]]

local function fail(message: string)
	print(message)
	process.exit(FAILED)
end

-- A figure's value as the tables print it, led by the sign given
local function show(figure: string, value: number?, sign: string?): string
	-- Only what is not a number differs from itself
	if value == nil or value ~= value then
		return NONE
	elseif figure == SHARE then
		return string.format(`%{sign or ""}.1f%%`, value * PERCENT)
	end

	local places: number = (math.abs(value) >= WIDE or value % 1 == 0) and 0 or 3

	return string.format(`%{sign or ""}.{places}f`, value)
end

-- Prints rows of cells under their heads, each column as wide as its widest cell
local function printTable(rows: { { string } })
	local widths: { number } = {}
	for _, cells: { string } in rows do
		for column: number, cell: string in cells do
			widths[column] = math.max(widths[column] or 0, #cell)
		end
	end

	for _, cells: { string } in rows do
		local padded: { string } = {}
		for column: number, cell: string in cells do
			table.insert(padded, `{cell}{string.rep(" ", widths[column] - #cell)}`)
		end

		print((string.gsub(table.concat(padded, GAP), "%s+$", "")))
	end
end

--[[
    Prints one text's figures, a column a seed and the median. Judged
    against itself, a text gives its rows in the table's order, each old
    value the median of its seeds
--]]

local function printFigures(session: Read.Session)
	local seeds: { number } = {}
	for _, bySeed: { [number]: Read.Figures } in session.loads do
		for seed: number in bySeed do
			if not table.find(seeds, seed) then
				table.insert(seeds, seed)
			end
		end
	end

	table.sort(seeds)

	local head: { string } = { "load", "figure" }
	for _, seed: number in seeds do
		table.insert(head, `seed {seed}`)
	end

	table.insert(head, "median")

	local rows: { { string } } = { head }
	for _, row: Judge.Row in Judge.compare({ session, session, session, session }).rows do
		local cells: { string } = { row.load, row.figure }
		for _, seed: number in seeds do
			local figures: Read.Figures? = session.loads[row.load][seed]
			table.insert(cells, show(row.figure, figures and figures[row.figure]))
		end

		table.insert(cells, show(row.figure, row.old))
		table.insert(rows, cells)
	end

	printTable(rows)
end

-- Prints each session's loop median, then every figure of the two builds with its change, its noise and its verdict
local function printVerdicts(sessions: { Read.Session })
	local result: Judge.Result = Judge.compare(sessions)

	local loops: { string } = {}
	for index: number, loop: number in result.loops do
		table.insert(loops, `{NAMES[index]} {string.format("%.3f", loop)}`)
	end

	print(`Loop medians, µs: {table.concat(loops, ", ")}`)

	local rows: { { string } } = { { "load", "figure", "old", "new", "change", "noise", "verdict" } }
	for _, row: Judge.Row in result.rows do
		table.insert(rows, {
			row.load,
			row.figure,
			show(row.figure, row.old),
			show(row.figure, row.new),
			show(row.figure, row.change, "+"),
			show(row.figure, row.noise),
			row.work and `{row.verdict}, {row.work}` or row.verdict,
		})
	end

	printTable(rows)
end

local paths: { string } = process.args
if #paths ~= 1 and #paths ~= #NAMES then
	return fail(USAGE)
end

local sessions: { Read.Session } = {}
local loops: { number } = {}
local cut: { string } = {}

for index: number, path: string in paths do
	if not fs.isFile(path) then
		return fail(`{path} is not a file`)
	end

	local read: boolean, session: any = pcall(Read.text, fs.readFile(path))
	if not read then
		return fail(`{path}: {session}`)
	end

	table.insert(sessions, session)
	table.move(session.loops, 1, #session.loops, #loops + 1, loops)

	for _, figure: string in session.cut do
		table.insert(cut, #paths == 1 and figure or `{NAMES[index]} {figure}`)
	end
end

print(Judge.label(loops))

if #sessions == 1 then
	printFigures(sessions[1])
else
	printVerdicts(sessions)
end

if #cut > 0 then
	print(`Cut short: {table.concat(cut, ", ")}`)
end
