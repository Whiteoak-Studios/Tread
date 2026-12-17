--[[
    G7's pairing: one shooter's reports matched with its fixture results by
    their unwrapped counters into a tally, and the line a case prints of it
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Shots = require(ServerScriptService.Server.Fixtures.Shots)
local Types = require(ServerScriptService.Server.Config.Types.Hits)

local SEQUENCES: number = require(ReplicatedStorage.Shared.Dev.BallisticsConfig).sequences
local MILLISECONDS: number = Frames.MILLISECONDS
local MEDIAN: number = 0.5
local PERCENT: number = 100
local SEPARATOR: string = "; " -- Between the parts of one line

type Report = Types.Report
type Tally = Types.Tally

local Pairing = {}

-- A share as a percentage to a tenth, or a dash with nothing to divide by
local function percent(rate: number?): string
	if rate == nil then
		return "-"
	end

	return string.format("%.1f%%", rate * PERCENT)
end

-- A count over a total, nil with no total
local function over(count: number, total: number): number?
	if total == 0 then
		return nil
	end

	return count / total
end

--[[
    Pairs one shooter's reports with its fixture results: the results in
    the order they were fired, each 6-bit sequence unwrapped against the one
    before, so a lost command leaves a gap while fewer than 64 go missing in
    a row, and each matched to the report of the same counter. Pure
--]]

function Pairing.pair(reports: { Report }, results: { Shots.Result }): Tally
	local tally: Tally = {
		paired = 0,
		lost = 0,
		unpaired = 0,
		either = 0,
		agree = 0,
		clientOnly = 0,
		serverOnly = 0,
		otherBody = 0,
		clientHits = 0,
		misses = {},
		outside = 0,
		eitherRate = nil,
		pairedRate = nil,
		clientRate = nil,
	}

	local byCounter: { [number]: Report } = {}
	for _, report: Report in reports do
		byCounter[report.counter] = report
	end

	-- Fired once a command, so a tick names one shot
	local fired: { Shots.Result } = table.clone(results)
	table.sort(fired, function (a: Shots.Result, b: Shots.Result): boolean
		return a.fired < b.fired
	end)

	local counter: number = -1

	for _, result: Shots.Result in fired do
		local step: number = (result.sequence - counter) % SEQUENCES
		if step == 0 then
			step = SEQUENCES
		end

		counter += step

		local strike: Shots.Strike? = result.strike
		local reason: string? = result.reason
		if not strike and reason then
			tally.misses[reason] = (tally.misses[reason] or 0) + 1
		end

		if not result.inside then
			tally.outside += 1
		end

		local report: Report? = byCounter[counter]
		if not report then
			tally.unpaired += 1
			continue
		end

		byCounter[counter] = nil
		tally.paired += 1

		-- The struck character's slot, which a handle keeps private, against the slot alone the client reports
		local server: number? = strike and (strike.target :: any)._slot
		local client: number? = report.target

		if client ~= nil then
			tally.clientHits += 1
		end

		if server ~= nil or client ~= nil then
			tally.either += 1
		end

		if server ~= nil and server == client then
			tally.agree += 1
		elseif server ~= nil and client ~= nil then
			tally.otherBody += 1
		elseif client ~= nil then
			tally.clientOnly += 1
		elseif server ~= nil then
			tally.serverOnly += 1
		end
	end

	for _ in byCounter do
		tally.lost += 1
	end

	tally.eitherRate = over(tally.agree, tally.either)
	tally.pairedRate = over(tally.agree, tally.paired)
	tally.clientRate = over(tally.agree, tally.clientHits)

	return tally
end

--[[
    One case's line: every rate, since which shots the agreement is taken
    over is still open, the counts behind them, the server's misses by
    reason, the claims outside the band, what went unpaired, and the p50 of
    the pings measured
--]]

function Pairing.line(name: string, tally: Tally, pings: { number }): string
	local reasons: { string } = {}
	for reason: string, count: number in tally.misses do
		table.insert(reasons, `{reason} {count}`)
	end

	table.sort(reasons)

	local missed: string = "none"
	if #reasons > 0 then
		missed = table.concat(reasons, ", ")
	end

	local ping: string =
		string.format("ping p50 %.0f ms over %d reads", Frames.percentile(pings, MEDIAN) * MILLISECONDS, #pings)
	local either: string = `agreement {percent(tally.eitherRate)} of {tally.either} either side hit`
	local paired: string = `{percent(tally.pairedRate)} of {tally.paired} paired`
	local client: string = `{percent(tally.clientRate)} of {tally.clientHits} the shooter saw hit`
	local sides: string =
		`{tally.agree} agreed, {tally.clientOnly} client only, {tally.serverOnly} server only, {tally.otherBody} other body`
	local rest: string = `{tally.outside} outside the band, {tally.lost} reports and {tally.unpaired} results unpaired`
	local parts: { string } = { ping, `{either}, {paired}, {client}`, sides, `server misses {missed}`, rest }

	return `HitAgreement {name}: {table.concat(parts, SEPARATOR)}`
end

return Pairing
