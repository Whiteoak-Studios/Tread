--[[
    What anti-ESP answers without changing a pair: why a slot is sent to a
    viewer or held back, for a tap, and what isHidden would answer now for
    each of the relay's viewers, for its workers' stand-in
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Relay = require(script.Parent.Parent.Relay)
local Slots = require(script.Parent.Parent.Slots)
local Store = require(script.Parent.Store)
local Tap = require(script.Parent.Parent.Parent.Codec.Tap)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local SLOTS: number = Constants.SLOTS
local BITS: number = Constants.BYTE_BITS -- A byte's, each one slot's answer in a viewer's row
local ROW_BYTES: number = SLOTS // BITS -- A viewer's row of answers, one bit a slot
local NO_TEAM: number = 0 / 0 -- An answered team for none, which equals no team, itself included
local NONE: number = Store.NONE
local PLAYER: number = Store.PLAYER
local LYING: number = Store.LYING
local NPC: number = Store.NPC
local HIDDEN: number = Store.HIDDEN
local UNTESTED: number = Store.UNTESTED

type Answers = Types.Answers
type Key = Types.Key
type Reason = Tap.Reason
type Sight = Types.Sight
type Viewer = Relay.Viewer

local VERDICTS: { Reason } = { "Clear", "Hold", "FailOpen", "Hidden", "Untested" } -- Each verdict's send reason

local KindOf: { number } = Store.kindOf
local LifeOf: { number } = Store.lifeOf
local TeamValues: buffer = Store.teamValues
local TeamLives: buffer = Store.teamLives
local SightOf: { [Key]: number } = Store.sightOf
local Sights: { Sight } = Store.sights
local PairSights: { number } = Store.pairSights
local PairSlots: { number } = Store.pairSlots
local PairLives: { number } = Store.pairLives
local PairLying: { boolean } = Store.pairLying
local PairVerdicts: { number } = Store.pairVerdicts
local PairChecked: { number } = Store.pairChecked
local PairAsked: { number } = Store.pairAsked

-- What AntiEsp.answers hands out, and each asked viewer's row's first byte by its place in sights while it runs
local Answered: Answers = {
	kinds = buffer.create(SLOTS),
	teams = buffer.create(SLOTS * 8),
	visible = buffer.create(0),
	quiet = buffer.create(0),
}
local RowOf: { [number]: number } = {}

local Verdicts = {}

-- The team a slot's current life was given, nil for none
local function teamOf(slot: number, generation: number): number?
	if buffer.readu8(TeamLives, slot) ~= generation + 1 then
		return nil
	end

	return buffer.readf64(TeamValues, slot * 8)
end

--[[
    Why anti-ESP has a slot sent to a viewer, or held back from it, as the
    relay last asked: an NPC and a player carrying the viewer's team are
    never tested, and any other pair gives its verdict. A pair the relay
    never asked about is untested. It changes nothing, and only a tap asks
--]]

function Verdicts.reason(key: Key, slot: number): Reason
	if not Store.started then
		error("AntiEsp.reason ran before AntiEsp.start", 2)
	elseif not Slots.valid(slot) then
		error(`AntiEsp.reason takes one of the slot table's slots, not {slot}`, 2)
	end

	local kind: number = KindOf[slot + 1]
	if kind == NPC then
		return "Npc"
	end

	local index: number? = SightOf[key]
	if index == nil or kind == NONE then
		return "Untested"
	end

	local sight: Sight = Sights[index]
	local generation: number = LifeOf[slot + 1]
	local own: number? = sight.viewer.slot

	if kind == PLAYER and own ~= nil then
		local team: number? = teamOf(own, LifeOf[own + 1])
		if team ~= nil and teamOf(slot, generation) == team then
			return "Teammate"
		end
	end

	local pair: number = buffer.readu32(sight.targets, slot * 4)
	if pair == NONE or PairLives[pair] ~= Store.lifetime[slot + 1] then
		return "Untested"
	end

	return VERDICTS[PairVerdicts[pair]]
end

--[[
    What isHidden would answer if asked now, for a relay worker's stand-in,
    changing no pair: each slot's kind and its life's team, and two rows for
    each viewer in the list, by its place there. A slot's visible bit is set
    when the viewer's pair with it would answer visible on its own verdict,
    and its quiet bit when an ask would only stamp that pair asked, which
    AntiEsp.asked may then do in its place until the next slice. The
    stand-in shows a free slot, an NPC, a player carrying the team of the
    viewer's own slot, and a set visible bit, in that order
--]]

function Verdicts.answers(viewers: { Viewer }): Answers
	if not Store.started then
		error("AntiEsp.answers ran before AntiEsp.start", 2)
	elseif type(viewers) ~= "table" then
		error(`AntiEsp.answers takes the relay's viewers as a list, not a {typeof(viewers)}`, 2)
	end

	local kinds: buffer = Answered.kinds
	local teams: buffer = Answered.teams

	for slot: number = 0, SLOTS - 1 do
		buffer.writeu8(kinds, slot, KindOf[slot + 1])
		buffer.writef64(teams, slot * 8, teamOf(slot, LifeOf[slot + 1]) or NO_TEAM)
	end

	-- Rows a viewer, made again only when their count changes
	local size: number = #viewers * ROW_BYTES
	local visible: buffer = Answered.visible
	local quiet: buffer = Answered.quiet
	if buffer.len(visible) ~= size then
		visible = buffer.create(size)
		quiet = buffer.create(size)
		Answered.visible = visible
		Answered.quiet = quiet
	else
		buffer.fill(visible, 0, 0)
		buffer.fill(quiet, 0, 0)
	end

	for index: number, viewer: Viewer in viewers do
		local sight: number? = SightOf[viewer.key]
		if sight ~= nil then
			RowOf[sight] = (index - 1) * ROW_BYTES
		end
	end

	-- The round the asks will be in: the next one once a slice has run since the last
	local round: number = Store.round
	if Store.ran then
		round += 1
	end

	Store.answeredAt = Store.slice

	-- The schedule's clock at the last slice and the fail-open time, which each pair's fail-open below is measured on
	local now: number = Store.now
	local failOpen: number = Store.failOpen

	-- A viewer with no pair for a slot yet would make it hidden, so only made pairs can set a bit
	for pair: number = 1, Store.pairTop do
		local row: number? = RowOf[PairSights[pair]]
		if row == nil then
			continue
		end

		local slot: number = PairSlots[pair]
		local kind: number = KindOf[slot + 1]
		if kind ~= PLAYER and kind ~= LYING then
			continue
		end

		local lying: boolean = kind == LYING
		local verdict: number = PairVerdicts[pair]
		local checked: number = PairChecked[pair]
		local kept: boolean = true

		-- As the ask would leave it: afresh for a new life or a pair the relay left out of its last run, and for a
		-- sleep or a wake its verdict kept with its fail-open counted from now
		if PairLives[pair] ~= Store.lifetime[slot + 1] or PairAsked[pair] < round - 1 then
			verdict = UNTESTED
			checked = now
			kept = false
		elseif PairLying[pair] ~= lying then
			checked = now
			kept = false
		end

		local byte: number = row + slot // BITS
		local bit: number = bit32.lshift(1, slot % BITS)
		local failing: boolean = not lying and now - checked > failOpen

		if verdict < HIDDEN or failing then
			buffer.writeu8(visible, byte, bit32.bor(buffer.readu8(visible, byte), bit))
		end

		-- Kept as it is and not failing open while hidden, the ask would change nothing but its stamp
		if kept and (verdict < HIDDEN or not failing) then
			buffer.writeu8(quiet, byte, bit32.bor(buffer.readu8(quiet, byte), bit))
		end
	end

	for _, viewer: Viewer in viewers do
		local sight: number? = SightOf[viewer.key]
		if sight ~= nil then
			RowOf[sight] = nil
		end
	end

	return Answered
end

return Verdicts
