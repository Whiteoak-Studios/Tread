--[[
    The reveal timing's line: each timed reveal's legs, its reveals and its
    always-sent samples near and far, and the clock offset's bracket
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Sequence = require(Packages.Tread.Codec.Sequence)

local Common = require(script.Parent.Common)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local MILLISECONDS: number = Common.MILLISECONDS
local P50: number = Common.P50
local P95: number = Common.P95
local WORST: number = Common.WORST
local SEPARATOR: string = Common.SEPARATOR
local NAME: string = Common.NAME

type Legs = Types.Legs
type Reveal = Types.Reveal
type Sample = Types.Sample
type Timing = Types.Timing

local TimingLine = {}

--[[
    A timed reveal's legs in ms: seen to verdict, verdict to send, send to
    arrival, arrival to draw, seen to draw end to end, and its first drawn
    pose's render time against the tick it was seen, met across the wrap;
    and in studs its rig against the server's root on that tick and at the
    draw, nil past the ring or while its report waits

    @ interval | seconds a relay tick
--]]

function TimingLine.legs(reveal: Reveal, interval: number): Legs
	local seen: number? = reveal.seen
	if seen == nil then
		error("A reveal never seen has no legs")
	end

	local drawX: number?, drawZ: number? = reveal.drawX, reveal.drawZ
	local atDraw: number? = nil
	if drawX and drawZ then
		atDraw = Common.across(reveal.x, reveal.z, drawX, drawZ)
	end

	return {
		verdict = (reveal.clearedAt - reveal.seenAt) * MILLISECONDS,
		send = (reveal.sentAt - reveal.clearedAt) * MILLISECONDS,
		arrival = (reveal.arrived - reveal.sentShared) * MILLISECONDS,
		draw = reveal.waited * MILLISECONDS,
		total = (reveal.drawn - reveal.seenShared) * MILLISECONDS,
		late = Sequence.difference(reveal.render, seen) * interval * MILLISECONDS,
		fromSeen = Common.across(reveal.x, reveal.z, reveal.seenX, reveal.seenZ),
		atDraw = atDraw,
	}
end

-- A figure in whole ms
local function ms(value: number): string
	return string.format("%d", math.round(value))
end

-- A distance in studs to a tenth
local function studs(value: number): string
	return string.format("%.1f", value)
end

-- A figure's p50, p95 and max by nearest rank, each written as given, -/-/- for none. It sorts the list in place
local function triple(values: { number }, write: (value: number) -> string): string
	if #values == 0 then
		return "-/-/-"
	end

	local p50: string = write(Frames.percentile(values, P50))
	local p95: string = write(Frames.percentile(values, P95))

	return `{p50}/{p95}/{write(Frames.percentile(values, WORST))}`
end

--[[
    One group of the timing line's reveals: its count with each reason it
    was cleared under, its count by status, then the p50, p95 and max of
    each timed one's legs in ms and of its rig's distances in studs
--]]

local function revealGroup(label: string, reveals: { Reveal }, interval: number): string
	local names: { string } = {} -- Each reason as first seen
	local reasons: { [string]: number } = {}
	local timed: number, unseen: number, undrawn: number, unreported: number = 0, 0, 0, 0

	local verdict: { number } = {}
	local send: { number } = {}
	local arrival: { number } = {}
	local draw: { number } = {}
	local total: { number } = {}
	local late: { number } = {}
	local fromSeen: { number } = {}
	local atDraw: { number } = {}

	for _, reveal: Reveal in reveals do
		if reasons[reveal.reason] == nil then
			reasons[reveal.reason] = 0
			table.insert(names, reveal.reason)
		end

		reasons[reveal.reason] += 1

		if reveal.seen == nil then
			unseen += 1
		elseif reveal.report == nil then
			unreported += 1
		elseif reveal.report ~= "Drawn" then
			undrawn += 1
		else
			timed += 1

			local legs: Legs = TimingLine.legs(reveal, interval)
			table.insert(verdict, legs.verdict)
			table.insert(send, legs.send)
			table.insert(arrival, legs.arrival)
			table.insert(draw, legs.draw)
			table.insert(total, legs.total)
			table.insert(late, legs.late)
			table.insert(fromSeen, legs.fromSeen)

			local drawnAt: number? = legs.atDraw
			if drawnAt then
				table.insert(atDraw, drawnAt)
			end
		end
	end

	local statuses: string = `{timed} timed, {unseen} never seen, {undrawn} undrawn, {unreported} unreported`
	local figures: { string } = {
		`ms p50/p95/max seen to verdict {triple(verdict, ms)}`,
		`verdict to send {triple(send, ms)}`,
		`send to arrival {triple(arrival, ms)}`,
		`arrival to draw {triple(draw, ms)}`,
		`seen to draw {triple(total, ms)}`,
		`on-screen late {triple(late, ms)}`,
		`studs p50/p95/max from seen {triple(fromSeen, studs)}`,
		`from server at draw {triple(atDraw, studs)}`,
	}

	return `{Common.ending(label, #reveals, names, reasons)}: {statuses}: {table.concat(figures, ", ")}`
end

-- One group of the always-sent samples: its count, then the p50, p95 and max of each figure
local function sampleGroup(label: string, samples: { Sample }): string
	local lag: { number } = {}
	local fromRender: { number } = {}
	local atDraw: { number } = {}
	for _, sampled: Sample in samples do
		table.insert(lag, sampled.lag)
		table.insert(fromRender, sampled.fromRender)
		table.insert(atDraw, sampled.atDraw)
	end

	local figures: { string } = {
		`ms lag {triple(lag, ms)}`,
		`studs from render tick {triple(fromRender, studs)}`,
		`from server at draw {triple(atDraw, studs)}`,
	}

	return `always sent {label} {#samples}: {table.concat(figures, ", ")}`
end

--[[
    The window's reveal timing line: its reveals near and far of the radius
    root to root as each was sent, then, with the baseline kept, the
    always-sent samples near and far, then the clock offset's bracket, the
    timed legs' p95 gap from their end to end figure and what never got its
    figure, past the ring or still waiting for a tick after it, headed by
    the name given
--]]

function TimingLine.timingLine(timing: Timing, name: string?): string
	local nearby: { Reveal } = {}
	local far: { Reveal } = {}
	local gaps: { number } = {} -- Each timed reveal's legs summed against its end to end figure
	for _, reveal: Reveal in timing.reveals do
		table.insert(reveal.distance <= timing.near and nearby or far, reveal)

		if reveal.seen ~= nil and reveal.report == "Drawn" then
			local legs: Legs = TimingLine.legs(reveal, timing.interval)
			table.insert(gaps, math.abs(legs.total - legs.verdict - legs.send - legs.arrival - legs.draw))
		end
	end

	local parts: { string } = {
		revealGroup("near", nearby, timing.interval),
		revealGroup("far", far, timing.interval),
	}

	if timing.baseline then
		local nearSamples: { Sample } = {}
		local farSamples: { Sample } = {}
		for _, sampled: Sample in timing.samples do
			table.insert(sampled.near and nearSamples or farSamples, sampled)
		end

		table.insert(parts, sampleGroup("near", nearSamples))
		table.insert(parts, sampleGroup("far", farSamples))
	end

	local lo: string = timing.ups > 0 and ms(timing.lo * MILLISECONDS) or "-"
	local hi: string = timing.downs > 0 and ms(timing.hi * MILLISECONDS) or "-"
	local crossed: string = (timing.ups > 0 and timing.downs > 0 and timing.lo > timing.hi) and " crossed" or ""
	local gap: string = #gaps > 0 and ms(Frames.percentile(gaps, P95)) or "-"
	local offset: string = `clock offset ms {lo} to {hi}{crossed} from {timing.ups} up and {timing.downs} down`

	local past: number = timing.past + #timing.waiting
	table.insert(parts, `{offset}, legs against seen to draw ms p95 {gap}, {past} past the ring`)
	table.insert(parts, `near within {timing.near} studs at the reveal`)

	return `{name or NAME} reveal timing, real players {timing.players}: {table.concat(parts, SEPARATOR)}`
end

return TimingLine
