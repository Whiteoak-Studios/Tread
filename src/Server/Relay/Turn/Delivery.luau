--[[
    The dev window's band records and forced reveals, batched by list on
    the front and on each worker. Only a worker result taken in counts
--]]

--!strict
--!native
local FLAG: number = 2 ^ 1 -- In a worker's own hand-in, beside the resend flag
local COUNTS: number = 5 -- Two pairs of placed and cut counts, then the slots marked for a fresh reveal
local BYTES: number = COUNTS * 4 -- A u32 each at the end of a diagnostic result

local Delivery = {
	FLAG = FLAG,
	FLAGS_AT = 6, -- The byte holding flags in a worker's own hand-in
	BYTES = BYTES,

	on = false,
	from = 0,
	floorPlaced = 0,
	floorCut = 0,
	fillPlaced = 0,
	fillCut = 0,
	forcedReveals = 0,
}

-- The front starts fresh for each window. Each worker starts fresh for each round, even after one given up
function Delivery.reset(on: boolean, from: number)
	Delivery.on = on
	Delivery.from = from
	Delivery.floorPlaced = 0
	Delivery.floorCut = 0
	Delivery.fillPlaced = 0
	Delivery.fillCut = 0
	Delivery.forcedReveals = 0
end

-- A worker's counts for this round alone, on the internal result after any failure text
function Delivery.write(data: buffer, at: number)
	buffer.writeu32(data, at, Delivery.floorPlaced)
	buffer.writeu32(data, at + 4, Delivery.floorCut)
	buffer.writeu32(data, at + 8, Delivery.fillPlaced)
	buffer.writeu32(data, at + 12, Delivery.fillCut)
	buffer.writeu32(data, at + 16, Delivery.forcedReveals)
end

-- The front takes the round's counts once with the rest of its result
function Delivery.land(data: buffer)
	local at: number = buffer.len(data) - BYTES
	Delivery.floorPlaced += buffer.readu32(data, at)
	Delivery.floorCut += buffer.readu32(data, at + 4)
	Delivery.fillPlaced += buffer.readu32(data, at + 8)
	Delivery.fillCut += buffer.readu32(data, at + 12)
	Delivery.forcedReveals += buffer.readu32(data, at + 16)
end

return Delivery
