--[[
    What the probe's files share: the hull's points, each set's and each
    ending's name, the ring's first tick, the shares a percentile is read
    at, and the endings, distances and ring entries more than one reads
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local SLOT_IDS: number = 4096 -- A character's id is its slot plus its generation times this, as the record packs it
local MILLISECONDS: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local P50: number = 0.5
local P95: number = 0.95
local WORST: number = 1 -- The share of the reads at or under the worst
local SEPARATOR: string = "; " -- Between the parts of one line
local BODY_SET: string = "body" -- The points anti-ESP aims at, which G8's line counts
local HULL_SET: string = "hull" -- The hull's center and corners
local NAME: string = "G8" -- What a probe's lines are headed with when it is given no name
local SENT: string = "sent" -- A lenient episode ended on a tick its viewer was sent the target
local UNSEEN: string = "unseen" -- One ended on an unsent tick the target wasn't visible
local NO_TICK: number = -1 -- A ring entry's tick before its first

-- The hull's center, then its eight corners, as shares of its half size along its own axes, its -Z the way it faces
-- and its +X its right
local POINTS: { Vector3 } = {
	Vector3.zero,
	Vector3.new(-1, -1, -1),
	Vector3.new(-1, -1, 1),
	Vector3.new(-1, 1, -1),
	Vector3.new(-1, 1, 1),
	Vector3.new(1, -1, -1),
	Vector3.new(1, -1, 1),
	Vector3.new(1, 1, -1),
	Vector3.new(1, 1, 1),
}

type Stamp = Types.Stamp

local Common = {
	SLOT_IDS = SLOT_IDS,
	MILLISECONDS = MILLISECONDS,
	P50 = P50,
	P95 = P95,
	WORST = WORST,
	SEPARATOR = SEPARATOR,
	BODY_SET = BODY_SET,
	HULL_SET = HULL_SET,
	NAME = NAME,
	SENT = SENT,
	UNSEEN = UNSEEN,
	NO_TICK = NO_TICK,
	POINTS = POINTS,
}

-- One ending's count with its reasons by name in parentheses, the parentheses left out at none
function Common.ending(label: string, count: number, names: { string }, reasons: { [string]: number }): string
	if count == 0 then
		return `{label} 0`
	end

	table.sort(names)

	local parts: { string } = {}
	for _, reason: string in names do
		table.insert(parts, `{reason} {reasons[reason]}`)
	end

	return `{label} {count} ({table.concat(parts, ", ")})`
end

-- Studs across the ground between two points given by their X and Z
function Common.across(x: number, z: number, toX: number, toZ: number): number
	local dx: number = x - toX
	local dz: number = z - toZ

	return math.sqrt(dx * dx + dz * dz)
end

-- The ring's entry holding a relay tick, nil before that tick is stamped and once the ring has gone past it
function Common.stampOf(ring: { Stamp }, tick: number): Stamp?
	local stamp: Stamp = ring[tick % #ring + 1]
	return stamp.tick == tick and stamp or nil
end

return Common
