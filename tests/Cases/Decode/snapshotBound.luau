--[[
    A snapshot slot's look may fill the slot table's 64 B and its held item
    16 B, and a read refuses a look or held item whose length passes that
--]]

--!strict
local Environment = require("../../Environment")
local Refuses = require("../../Fixtures/Codec/Refuses")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local LOOK_AT: number = 12 -- The slot's look length, after the 8 B header, its id and its kind and rig codes
local LOOK_FILL: number = 7 -- What every byte of the look holds, so a part read from another offset shows
local HELD_FILL: number = 9

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local Constants: any = globals.require(tread.Constants)
	local Tap: any = globals.require(tread.Codec.Tap)

	-- One slot whose look and held item each fill their bound reads back whole
	local look: buffer = buffer.create(Constants.MAX_LOOK)
	local held: buffer = buffer.create(Constants.MAX_HELD)
	buffer.fill(look, 0, LOOK_FILL)
	buffer.fill(held, 0, HELD_FILL)

	local slot: { [string]: any } = { slot = 3, generation = 2, kind = "Body", rig = "B", look = look, held = held }
	local full: buffer = Tap.writeSnapshot({ hash = 4, slots = { slot } })
	local read: any = Tap.readSnapshot(full).slots[1]
	if buffer.tostring(read.look) ~= buffer.tostring(look) or buffer.tostring(read.held) ~= buffer.tostring(held) then
		return false, "A look and a held item at their bounds read back as other bytes"
	end

	-- A length one past either bound is refused, naming the part's bytes and its bound
	local parts: { { number } } = {
		{ LOOK_AT, Constants.MAX_LOOK },
		{ LOOK_AT + 1 + Constants.MAX_LOOK, Constants.MAX_HELD },
	}

	for _, part: { number } in parts do
		local past: buffer = buffer.create(buffer.len(full))
		buffer.copy(past, 0, full)
		buffer.writeu8(past, part[1], part[2] + 1)

		local text: string = `part of {part[2] + 1} B passes its {part[2]} B`
		local refused: boolean, why: string = Refuses(text, Tap.readSnapshot, past)
		if not refused then
			return false, `A part of {part[2] + 1} B past its {part[2]} B was read: {why}`
		end
	end

	return true, nil
end
