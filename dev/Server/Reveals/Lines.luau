--[[
    The probe's lines of its late reveals: each episode's own, a window's by
    the point that opened each and by distance, length and end, and the
    summary's counts under each reading
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Common = require(script.Parent.Common)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)

local BODY: { string } = require(ServerScriptService.Server.Config.Reveals).body
local GRACE: number = require(ServerScriptService.Server.Config.Reveals).grace
local LONGEST: number = require(ServerScriptService.Server.Config.Reveals).longest
local P50: number = Common.P50
local P95: number = Common.P95
local SEPARATOR: string = Common.SEPARATOR
local CENTER: number = 1 -- The hull's center, the first of its points
local BODY_SET: string = Common.BODY_SET
local HULL_SET: string = Common.HULL_SET
local HULL_ONLY: string = "hull only" -- The summary's group of hull reveals that began with no body point open
local GROUPS: { string } = { BODY_SET, HULL_SET, HULL_ONLY } -- In the order the summary prints them
local READINGS: { string } = { "lenient", "strict" } -- Each reading, in the order the summary prints them
local LEVELS: { number } = { 1, -1 } -- The corners' shares up the hull, the top four first, as the summary groups them
local NAME: string = Common.NAME
local SENT: string = Common.SENT
local UNSEEN: string = Common.UNSEEN
local POINTS: { Vector3 } = Common.POINTS

-- The stats figures the line by distance, length and end gives the p50 and p95 of over the window's reads, the relay's
-- budget's and anti-ESP's
local FIGURES: { string } = {
	"relayOver",
	"relayLeft",
	"farHalved",
	"antiEspTests",
	"antiEspHidden",
	"antiEspFailOpens",
}

type Episode = RevealShapes.Episode

local Lines = {}

--[[
    A point's plain name in its set: a body point by its configured name,
    and of the hull the center, or a corner by its height, then front or
    back along the facing, then its side
--]]

local function nameOf(set: string, index: number): string
	if set == BODY_SET then
		return BODY[index]
	elseif index == CENTER then
		return "center"
	end

	local share: Vector3 = POINTS[index]
	local height: string = share.Y > 0 and "top" or "bottom"
	local depth: string = share.Z < 0 and "front" or "back"
	local side: string = share.X < 0 and "left" or "right"

	return `{height} {depth} {side}`
end

--[[
    An episode's line, as each prints, naming its set and the point that
    opened it, for a hull episode whether a body point was open as it began,
    and ending with the target's speed across the ground
--]]

function Lines.describe(episode: Episode): string
	local who: string = `{episode.viewer} saw {episode.target}`
	local measure: string = string.format("%.1f studs away for %d relay ticks", episode.distance, episode.length)
	local since: string = `from tick {episode.start}, anti-ESP's reason {episode.reason}`
	local name: string = nameOf(episode.set, episode.point)
	local opened: string = string.format("opened at point %d (%s, %.2f studs up)", episode.point, name, episode.height)
	local speed: string = string.format("horizontal speed %.1f studs/s", episode.speed)

	if episode.set == HULL_SET then
		local body: string = episode.hullOnly and HULL_ONLY or "a body point open too"
		opened = `{opened}, {body}`
	end

	return `G8 {episode.set} {episode.reading} late reveal: {who} {measure} {since}, {opened}, {speed}`
end

--[[
    One line of a window's late reveals by the point whose ray opened each,
    each set by its own points under each reading: the body set's by name,
    then the hull's center, its four top corners and its four bottom
    corners, each corner group with its total, headed by the name given
--]]

function Lines.byPoint(episodes: { Episode }, name: string?): string
	local tallies: { [string]: { [string]: { number } } } = { [BODY_SET] = {}, [HULL_SET] = {} }
	for _, reading: string in READINGS do
		tallies[BODY_SET][reading] = table.create(#BODY, 0)
		tallies[HULL_SET][reading] = table.create(#POINTS, 0)
	end

	for _, episode: Episode in episodes do
		local tally: { number } = tallies[episode.set][episode.reading]
		tally[episode.point] += 1
	end

	local lines: { string } = {}
	for _, reading: string in READINGS do
		local tally: { number } = tallies[BODY_SET][reading]
		local points: { string } = {}

		for index: number, point: string in BODY do
			table.insert(points, `{point} {tally[index]}`)
		end

		table.insert(lines, `{BODY_SET} {reading} {table.concat(points, ", ")}`)
	end

	for _, reading: string in READINGS do
		local tally: { number } = tallies[HULL_SET][reading]
		local groups: { string } = { `{HULL_SET} {reading} center {tally[CENTER]}` }

		for _, up: number in LEVELS do
			local total: number = 0
			local corners: { string } = {}

			for index: number, share: Vector3 in POINTS do
				if share.Y == up then
					total += tally[index]
					table.insert(corners, `{nameOf(HULL_SET, index)} {tally[index]}`)
				end
			end

			local group: string = up > 0 and "top" or "bottom"
			table.insert(groups, `{group} corners {total} ({table.concat(corners, ", ")})`)
		end

		table.insert(lines, table.concat(groups, ", "))
	end

	return `{name or NAME} late reveals by the point that opened them: {table.concat(lines, SEPARATOR)}`
end

--[[
    One group of the body set's lenient episodes in the line by distance,
    length and end: its count, then by length from the grace plus one to
    the longest, which counts every longer one too, then by how each ended
--]]

local function lenientGroup(label: string, episodes: { Episode }): string
	local lengths: { number } = table.create(LONGEST - GRACE, 0)
	local counts: { [string]: number } = { [SENT] = 0, [UNSEEN] = 0 }
	local names: { [string]: { string } } = { [SENT] = {}, [UNSEEN] = {} } -- Each ending's reasons as first seen
	local reasons: { [string]: { [string]: number } } = { [SENT] = {}, [UNSEEN] = {} }
	local unended: number = 0

	for _, episode: Episode in episodes do
		local bin: number = math.min(episode.length, LONGEST) - GRACE
		lengths[bin] += 1

		local ended: string? = episode.ended
		local reason: string? = episode.endReason
		if ended == nil or reason == nil then
			unended += 1
			continue
		end

		counts[ended] += 1

		local tally: { [string]: number } = reasons[ended]
		if tally[reason] == nil then
			tally[reason] = 0
			table.insert(names[ended], reason)
		end

		tally[reason] += 1
	end

	local bins: { string } = {}
	for index: number, count: number in lengths do
		local length: number = GRACE + index
		local named: string = length < LONGEST and `{length} ticks` or `{length} or more`
		table.insert(bins, `{named} {count}`)
	end

	local parts: { string } = {
		`{label} {#episodes}: {table.concat(bins, ", ")}`,
		Common.ending(SENT, counts[SENT], names[SENT], reasons[SENT]),
		Common.ending(UNSEEN, counts[UNSEEN], names[UNSEEN], reasons[UNSEEN]),
		`unended {unended}`,
	}

	return table.concat(parts, ", ")
end

--[[
    A window's line of the body set's lenient late reveals, which G8's line
    counts, near and far by their distance at their start against near,
    each by length and how it ended, then the p50 and p95 over the window's
    reads of the relay's budget's and anti-ESP's figures, headed by the name

    @ near | studs, anti-ESP's nearRadius
--]]

function Lines.ends(episodes: { Episode }, near: number, samples: { [string]: { number } }, name: string?): string
	local nearby: { Episode } = {}
	local far: { Episode } = {}
	for _, episode: Episode in episodes do
		if episode.set ~= BODY_SET or episode.reading ~= "lenient" then
			continue
		end

		table.insert(episode.distance <= near and nearby or far, episode)
	end

	local figures: { string } = {}
	for _, figure: string in FIGURES do
		local values: { number } = samples[figure] or {}
		table.insert(
			figures,
			string.format("%s %.3f/%.3f", figure, Frames.percentile(values, P50), Frames.percentile(values, P95))
		)
	end

	local parts: { string } = {
		lenientGroup("near", nearby),
		lenientGroup("far", far),
		`near within {near} studs at its start`,
		`p50/p95 over the reads {table.concat(figures, ", ")}`,
	}

	return `{name or NAME} body lenient late reveals by distance, length and end: {table.concat(parts, SEPARATOR)}`
end

-- Late reveals a viewer-hour, a dash with no time watched
local function rate(count: number, hours: number): string
	if hours <= 0 then
		return "-"
	end

	return string.format("%.2f", count / hours)
end

-- Every group's count under each reading, each at zero
local function zeroCounts(): { [string]: { [string]: number } }
	local counts: { [string]: { [string]: number } } = {}
	for _, group: string in GROUPS do
		counts[group] = { lenient = 0, strict = 0 }
	end

	return counts
end

-- Counts an episode under its set, and under the hull-only group too when it is one
local function countInto(counts: { [string]: { [string]: number } }, episode: Episode)
	counts[episode.set][episode.reading] += 1

	if episode.hullOnly then
		counts[HULL_ONLY][episode.reading] += 1
	end
end

--[[
    The summary line's counts, each group's under each reading: the body
    set's first, which G8's line reads, then the hull set's and the
    hull-only reveals', each for every viewer, real players alone and every
    seed so far

    @ hours | the window's viewer-hours, realHours its real players' and pooledHours every seed's so far
--]]

function Lines.counts(
	found: { Episode },
	pooled: { Episode },
	hours: number,
	realHours: number,
	pooledHours: number
): string
	local window: { [string]: { [string]: number } } = zeroCounts()
	local real: { [string]: { [string]: number } } = zeroCounts()
	local seeds: { [string]: { [string]: number } } = zeroCounts()

	for _, episode: Episode in found do
		countInto(window, episode)

		if episode.real then
			countInto(real, episode)
		end
	end

	for _, episode: Episode in pooled do
		countInto(seeds, episode)
	end

	local parts: { string } = {}
	for _, group: string in GROUPS do
		local all: { [string]: number } = window[group]
		local players: { [string]: number } = real[group]
		local every: { [string]: number } = seeds[group]

		local lenient: string = `lenient {all.lenient} ({rate(all.lenient, hours)} a viewer-hour)`
		local strict: string = `strict {all.strict} ({rate(all.strict, hours)} a viewer-hour)`
		local realLenient: string = `lenient {players.lenient} ({rate(players.lenient, realHours)})`
		local realStrict: string = `strict {players.strict} ({rate(players.strict, realHours)})`
		local pooledLenient: string = `lenient {rate(every.lenient, pooledHours)}`
		local pooledStrict: string = `strict {rate(every.strict, pooledHours)}`

		table.insert(parts, `{group} {lenient}, {strict}`)
		table.insert(parts, `real players alone {group} {realLenient}, {realStrict} a viewer-hour`)
		table.insert(parts, `every seed so far {group} {pooledLenient}, {pooledStrict} a viewer-hour`)
	end

	return table.concat(parts, SEPARATOR)
end

return Lines
