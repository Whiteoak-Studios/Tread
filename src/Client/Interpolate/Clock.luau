--[[
    What each block moves as it lands: its u16 tick unwrapped against the
    newest and the delay grown for its lateness, its sequence acknowledged,
    and whether it straggles from the view before; and the check for start
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local Store = require(script.Parent.Store)

local WIRE: number = Constants.U16_VALUES -- The values a u16 wire tick holds
local MASK: number = 2 ^ Constants.ACK_MASK_BITS - 1 -- The acknowledgment mask's bits

local Clock = {}

-- Errors at the caller of a member that ran before start
function Clock.begun(member: string)
	if not Store.started then
		error(`Interpolate.{member} ran before Interpolate.start`, 3)
	end
end

-- Moves the acknowledgment to a block's sequence, newer ones shifting the mask and older ones setting their bit
function Clock.acknowledge(sequence: number)
	if not Store.acking then
		Store.acking = true
		Store.acknowledged = sequence
		Store.mask = 0

		return
	end

	local ahead: number = Sequence.difference(sequence, Store.acknowledged)

	if ahead > 0 then
		if ahead > Constants.ACK_MASK_BITS then
			Store.mask = 0
		else
			-- The old newest lands on the highest bit the shift leaves clear
			Store.mask = bit32.band(bit32.bor(bit32.lshift(Store.mask, ahead), bit32.lshift(1, ahead - 1)), MASK)
		end

		Store.acknowledged = sequence
	elseif ahead < 0 and -ahead <= Constants.ACK_MASK_BITS then
		Store.mask = bit32.bor(Store.mask, bit32.lshift(1, -ahead - 1))
	end
end

--[[
    Unwraps a block's u16 tick against the newest, and for a newer one
    moves the newest and grows the delay by how much later than the clock
    expected it the block came, up to the ceiling
--]]

function Clock.arrive(wire: number): number
	if not Store.receiving then
		-- A view can start just before wrap and lose its first block.
		local since: number? = Store.since
		Store.receiving = true
		Store.newest = if since then since + Sequence.difference(wire, since % WIRE) else wire
		Store.newestAt = Store.clock

		return Store.newest
	end

	local tick: number = Store.newest + Sequence.difference(wire, Store.newest % WIRE)

	if tick > Store.newest then
		local late: number = (Store.newest + (Store.clock - Store.newestAt) * Store.rate - tick) / Store.rate

		Store.delay = math.min(math.max(Store.delay, Store.delayBase + late), Store.delayMax)
		Store.newest = tick
		Store.newestAt = Store.clock
	end

	return tick
end

--[[
    Whether a block's u16 tick is older than the tick the newest spectate
    start or end began its view at, so it is a straggler of the view before
--]]

function Clock.stale(wire: number): boolean
	local since: number? = Store.since
	if since == nil then
		return false
	end

	local reference: number = Store.receiving and Store.newest or since

	return reference + Sequence.difference(wire, reference % WIRE) < since
end

return Clock
