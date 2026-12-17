--[[
    A relay worker's own hand-in round-trips through its writer and readers
    with every call and viewer field at its edges, and an empty one carries
    its header alone
--]]

--!strict
local WireSides = require("../../Fixtures/Relay/WireSides")

local SLOTS: number = 4096 -- Constants.SLOTS
local TOP_SLOT: number = SLOTS - 1
local ROW_BYTES: number = SLOTS // 8
local U16_TOP: number = 2 ^ 16 - 1
local U32_TOP: number = 2 ^ 32 - 1
local VIEWERS: number = 300
local CALLS: number = 75 -- Past the 64 a call log starts with
local OWN_BYTES: number = 7 -- An own hand-in's header
local CALL_BYTES: number = 15
local HAND_BYTES: number = 58
local U8_TOP: number = 2 ^ 8 - 1

local pattern: (length: number, seed: number) -> buffer = WireSides.pattern
local same: (a: buffer, at: number, b: buffer, bAt: number, length: number) -> boolean = WireSides.same

type Check = (boolean, string) -> ()
type Sides = WireSides.Sides

--[[
    A worker's own hand-in at its edges: every call kind with its ids and
    values at their tops, more calls than a log starts with, and 300
    viewers with and without a slot, a target, a look, a return and a zoom,
    each with no target carrying its visible and quiet rows; then one with zero
--]]

local function own(s: Sides, check: Check)
	local Own: any = s.Own
	local calls: any = Own.calls()
	local queued: { { number } } = {
		{ Own.SHOT_NEAR, 1, TOP_SLOT, U32_TOP },
		{ Own.REVEAL, U32_TOP, 0, 0 },
		{ Own.REVEAL_ALL, 5, 0, 2 ^ 31 },
		{ Own.SET_DISTANCE, 6, 0, 0.125 },
		{ Own.REMOVE, 7, 0, 0 },
	}

	for index: number = #queued + 1, CALLS do
		queued[index] = { index % 5 + 1, index, index % SLOTS, index / 3 }
	end

	for _, call: { number } in queued do
		Own.call(calls, call[1], call[2], call[3], call[4])
	end

	local visible: buffer = pattern(VIEWERS * ROW_BYTES, 5)
	local quiet: buffer = pattern(VIEWERS * ROW_BYTES, 11)
	local targetless: number = 0
	local hands: { any } = {}
	for index: number = 1, VIEWERS do
		local watching: boolean = index % 3 == 0
		local slot: number? = nil
		if index % 4 == 1 then
			slot = 0
		elseif index % 4 == 2 then
			slot = TOP_SLOT
		elseif index % 4 == 3 then
			slot = index
		end

		local look: vector? = nil
		if index % 2 == 0 then
			look = vector.create(-1, 0, index / 1024)
		end

		local team: number = 0 / 0
		if index % 5 == 0 then
			team = -index
		end

		local target: number? = nil
		if watching then
			target = index + 1
		else
			targetless += 1
		end

		hands[index] = {
			id = index == VIEWERS and U32_TOP or index,
			slot = slot,
			target = target,
			position = vector.create(index * 0.5, -index, 8192 - index),
			look = look,
			acknowledged = index % 2 == 0 and U16_TOP or 0,
			received = index % 3 == 1 and U16_TOP or index,
			sequence = index % 7 == 0 and U16_TOP or index,
			back = not watching and index % 2 == 1,
			zoomed = index % 5 < 2,
			traffic = index * 1e9 + 0.5,
			team = team,
			row = (index - 1) * ROW_BYTES,
			delay = index % (U8_TOP + 1), -- 0 and 255 among them
		}
	end

	local data: buffer = Own.writeOwn(calls, hands, VIEWERS, visible, quiet, true)
	local size: number = OWN_BYTES + CALLS * CALL_BYTES + VIEWERS * HAND_BYTES + targetless * ROW_BYTES * 2
	check(Own.callCount(data) == CALLS, `The own hand-in carried {Own.callCount(data)} calls, not {CALLS}`)
	check(Own.resend(data), "The own hand-in lost its resend flag")
	check(buffer.len(data) == size, `The own hand-in took {buffer.len(data)} B, not {size} with two rows a turn`)

	for index: number, call: { number } in queued do
		local kind: number, id: number, slot: number, value: number = Own.readCall(data, index)
		check(
			kind == call[1] and id == call[2] and slot == call[3] and value == call[4],
			`Call {index} came back {kind} {id} {slot} {value}`
		)
	end

	local read: { any } = {}
	check(Own.readOwn(data, read) == VIEWERS, `The own hand-in's viewers didn't come back {VIEWERS}`)

	for index: number, hand: any in hands do
		local back: any = read[index]
		for _, field: string in
			{
				"id",
				"slot",
				"target",
				"position",
				"look",
				"acknowledged",
				"received",
				"sequence",
				"back",
				"zoomed",
				"traffic",
				"delay",
			}
		do
			check(back[field] == hand[field], `Viewer {index}'s {field} came back {back[field]}, not {hand[field]}`)
		end

		check(
			back.team == hand.team or (back.team ~= back.team and hand.team ~= hand.team),
			`Viewer {index}'s team came back {back.team}`
		)
		if hand.target == nil then
			check(same(data, back.row, visible, hand.row, ROW_BYTES), `Viewer {index}'s row came back other bytes`)
			check(
				same(data, back.row + ROW_BYTES, quiet, hand.row, ROW_BYTES),
				`Viewer {index}'s quiet row came back other bytes`
			)
		end
	end

	-- No viewers and no calls: the header alone, with no resend
	local empty: buffer = Own.writeOwn(Own.calls(), {}, 0, visible, quiet, false)
	check(buffer.len(empty) == 7 and Own.callCount(empty) == 0, `An empty own hand-in took {buffer.len(empty)} B`)
	check(not Own.resend(empty), "An own hand-in with no resend carried the flag")
	check(Own.readOwn(empty, read) == 0, "An empty own hand-in's viewers didn't come back 0")
end

return function (): (boolean, string | nil)
	local failure: string? = nil

	--[[
	    Keeps the first failed check's reason
	--]]

	local function check(passed: boolean, reason: string)
		if not passed and failure == nil then
			failure = reason
		end
	end

	own(WireSides.sides(), check)

	if failure ~= nil then
		return false, failure
	end

	return true, nil
end
