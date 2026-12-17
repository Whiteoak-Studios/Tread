--[[
    A clip's tap frames read, each relay tick unwrapped from the one before,
    and the search its lists of ticks are read by
--]]

--!strict
--!native
local Clip = {}

local Constants = require(script.Parent.Parent.Parent.Constants)
local PlaybackTypes = require(script.Parent.Parent.Config.Types.Playback)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local Tap = require(script.Parent.Parent.Parent.Codec.Tap)

local WRAP: number = Constants.U16_VALUES -- The values a u16 tick holds

type Limits = PlaybackTypes.Limits
type Parsed = PlaybackTypes.Parsed

-- The last index of an ascending list whose value is at or before a value, 0 for none
function Clip.latest(values: { number }, value: number): number
	local low: number = 1
	local high: number = #values
	local found: number = 0

	while low <= high do
		local middle: number = (low + high) // 2

		if values[middle] <= value then
			found = middle
			low = middle + 1
		else
			high = middle - 1
		end
	end

	return found
end

--[[
    Reads a list of tap frames from its first given index, each tick
    unwrapped from the one before, erroring naming the frame that isn't one,
    comes before the keyframe's tick or no later than the frame before, and
    for withheld frames one that carries an OwnerState
--]]

function Clip.parse(
	list: { buffer },
	from: number,
	start: number,
	limits: Limits,
	what: string,
	withheld: boolean
): { Parsed }
	local parsed: { Parsed } = {}
	local previous: number? = nil

	for index: number = from, #list do
		local data: any = list[index]
		if typeof(data) ~= "buffer" then
			error(`client:play's {what} {index} is a {typeof(data)}, not a buffer`, 0)
		end

		local read: boolean, result: any = pcall(Tap.read, data, limits)
		if not read then
			error(`client:play's {what} {index} isn't a tap frame: {result}`, 0)
		end

		local frame: Tap.Frame = result
		local reference: number = previous or start
		local tick: number = reference + Sequence.difference(frame.tick, reference % WRAP)

		if tick < start then
			error(`client:play's {what} {index} comes before the keyframe's relay tick`, 0)
		elseif previous ~= nil and tick <= previous then
			error(`client:play's {what} {index} is out of order, no later than the one before it`, 0)
		elseif withheld and frame.owner ~= nil then
			error(`client:play's {what} {index} carries an OwnerState, which no withheld frame does`, 0)
		end

		previous = tick
		table.insert(parsed, { tick = tick, frame = frame, index = index })
	end

	return parsed
end

return Clip
