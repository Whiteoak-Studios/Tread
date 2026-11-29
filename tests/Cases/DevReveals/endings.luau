--[[
    A scripted run of one pair marks each lenient episode with how it ended,
    sent or unseen, and the reason on that tick, leaves open and strict ones
    unmarked, and reads the reason only on the ticks that want it
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local SLOT: number = 7
local GENERATION: number = 1
local WANTED: number = 11 -- Ticks the reason is read on: every unsent visible one, and 5 and 10, which end an episode

-- One relay tick: what its blocks carried for the pair, and whether the exact test would find the target visible
type Tick = { entry: string?, visible: boolean }

local SCRIPT: { Tick } = {
	{ entry = "reveal", visible = true }, -- 1: sent, so untested
	{ entry = "hide", visible = false }, -- 2: unsent from here
	{ entry = nil, visible = true }, -- 3: a run starts
	{ entry = nil, visible = true }, -- 4: it passes the grace, so lenient opens from 3; strict opens
	{ entry = "reveal", visible = true }, -- 5: sent, which ends both
	{ entry = "hide", visible = false }, -- 6: unsent from here
	{ entry = nil, visible = true }, -- 7: a run starts
	{ entry = nil, visible = true }, -- 8: lenient opens from 7; strict opens
	{ entry = nil, visible = true }, -- 9
	{ entry = nil, visible = false }, -- 10: unseen, which ends both
	{ entry = nil, visible = true }, -- 11: a run starts; strict opens, its stretch from 6
	{ entry = nil, visible = true }, -- 12: lenient opens from 11
	{ entry = nil, visible = true }, -- 13
	{ entry = nil, visible = true }, -- 14: the last, both still open
}

-- The known answer: each lenient episode in the order they opened
type Lenient = { start: number, length: number, reason: string, ended: string?, endReason: string? }

local LENIENT: { Lenient } = {
	{ start = 3, length = 2, reason = "R3", ended = "sent", endReason = "R5" },
	{ start = 7, length = 3, reason = "R7", ended = "unseen", endReason = "R10" },
	{ start = 11, length = 4, reason = "R11", ended = nil, endReason = nil },
}

-- Each strict episode's start and length
local STRICT: { { number } } = { { 4, 1 }, { 8, 2 }, { 11, 4 } }

-- wantsReason's rows: body visible, hull visible, body lenient open, hull lenient open, both strict open, its answer
local ROWS: { { boolean } } = {
	{ true, false, false, false, false, true },
	{ false, true, false, false, false, true },
	{ false, false, true, false, false, true },
	{ false, false, false, true, false, true },
	{ false, false, false, false, true, false },
	{ false, false, false, false, false, false },
}

-- A decoded tap frame carrying one entry for the pair, or none
local function frameOf(entry: string?): { [string]: any }
	local reveals: { any } = {}
	local hides: { any } = {}

	if entry == "reveal" then
		table.insert(reveals, { slot = SLOT, generation = GENERATION, kind = "Player" })
	elseif entry == "hide" then
		table.insert(hides, { slot = SLOT, generation = GENERATION })
	end

	return { blocks = { { reveals = reveals, hides = hides, records = {} } } }
end

-- Why the episodes found differ from the known answer, or nil when they match
local function mismatch(found: { any }): string?
	local lenient: { any } = {}
	local strict: { any } = {}
	for _, episode: any in found do
		if episode.set ~= "body" then
			return `The hull set, never visible, counted a {episode.reading} episode`
		end

		table.insert(episode.reading == "lenient" and lenient or strict, episode)
	end

	if #lenient ~= #LENIENT or #strict ~= #STRICT then
		return `The run counted {#lenient} lenient and {#strict} strict episodes, not {#LENIENT} and {#STRICT}`
	end

	for index: number, want: Lenient in LENIENT do
		local episode: any = lenient[index]
		local had: string = `from {episode.start} for {episode.length}, reason {episode.reason}`
		local ending: string = `ended {episode.ended} on {episode.endReason}`

		if episode.start ~= want.start or episode.length ~= want.length or episode.reason ~= want.reason then
			return `Lenient episode {index} ran {had}, not from {want.start} for {want.length}, reason {want.reason}`
		elseif episode.ended ~= want.ended or episode.endReason ~= want.endReason then
			return `Lenient episode {index} {ending}, not ended {want.ended} on {want.endReason}`
		end
	end

	for index: number, want: { number } in STRICT do
		local episode: any = strict[index]
		if episode.start ~= want[1] or episode.length ~= want[2] then
			return `Strict episode {index} ran from {episode.start} for {episode.length}, not {want[1]} for {want[2]}`
		elseif episode.ended ~= nil or episode.endReason ~= nil then
			return `Strict episode {index} was marked ended {episode.ended} on {episode.endReason}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Reveals: any = loaded.require(server.Reveals)
	local grace: number = loaded.require(server.Config.Reveals).grace

	-- 1) The script, each tick as the probe's look runs it: both sightings reset, the body set tested while unsent,
	-- the reason read only when wanted, then both sets tracked
	local held: { [number]: number } = {}
	local body: any = Reveals.pair()
	local hull: any = Reveals.pair()
	local bodySeen: any = Reveals.sighting("body")
	local hullSeen: any = Reveals.sighting("hull")
	local found: { any } = {}
	local wanted: number = 0

	for tick: number, step: Tick in SCRIPT do
		Reveals.apply(held, frameOf(step.entry))

		local sent: boolean = held[SLOT] == GENERATION
		bodySeen.tick = tick
		bodySeen.sent = sent
		bodySeen.visible = not sent and step.visible
		hullSeen.tick = tick
		hullSeen.sent = sent
		hullSeen.visible = false

		if Reveals.wantsReason(body, hull, bodySeen, hullSeen) then
			wanted += 1
			bodySeen.reason = `R{tick}`
			hullSeen.reason = bodySeen.reason
		end

		Reveals.track(body, bodySeen, grace, found, "Viewer", "Target", false)
		Reveals.track(hull, hullSeen, grace, found, "Viewer", "Target", false)
	end

	local failure: string? = mismatch(found)
	if failure then
		return false, failure
	elseif wanted ~= WANTED then
		return false, `The reason was wanted on {wanted} of the {#SCRIPT} ticks, not {WANTED}`
	end

	-- 2) The reason is wanted only on a visible tick or one that may end an open lenient episode
	for index: number, row: { boolean } in ROWS do
		local rowBody: any = Reveals.pair()
		local rowHull: any = Reveals.pair()
		local rowBodySeen: any = Reveals.sighting("body")
		local rowHullSeen: any = Reveals.sighting("hull")

		rowBodySeen.visible = row[1]
		rowHullSeen.visible = row[2]

		if row[3] then
			rowBody.lenient = found[1]
		end

		if row[4] then
			rowHull.lenient = found[1]
		end

		if row[5] then
			rowBody.strict = found[2]
			rowHull.strict = found[2]
		end

		local wants: boolean = Reveals.wantsReason(rowBody, rowHull, rowBodySeen, rowHullSeen)
		if wants ~= row[6] then
			return false, `wantsReason gave {wants} for row {index}, not {row[6]}`
		end
	end

	return true, nil
end
