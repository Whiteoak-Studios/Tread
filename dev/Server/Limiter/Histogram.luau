--[[
    A fixed histogram of one reading, its bins made at full size with it so
    counting allocates nothing, with its maximum kept exact
--]]

--!strict
local Histogram = {}
Histogram.__index = Histogram

local WHOLE: number = 100 -- The percent of the whole count

type Fields = {
	_width: number, -- Each bin's width, in the reading's own unit
	_counts: { number }, -- Bin i counts the readings over i - 1 widths up to i widths, the first from 0 and below
	_total: number,
	_over: number, -- Readings past the top bin's upper edge
	_max: number, -- The largest reading, 0 until one is counted
}

-- An empty histogram of bins bins, each width wide
function Histogram.new(width: number, bins: number): Self
	return setmetatable({
		_width = width,
		_counts = table.create(bins, 0),
		_total = 0,
		_over = 0,
		_max = 0,
	}, Histogram)
end

-- Counts a reading in its bin, or apart when it is past the top bin's upper edge
function Histogram.add(self: Self, reading: number)
	self._total += 1
	self._max = math.max(self._max, reading)

	local bin: number = math.max(math.ceil(reading / self._width), 1)
	if bin > #self._counts then
		self._over += 1
	else
		self._counts[bin] += 1
	end
end

--[[
    The reading at a percent of the count: the upper edge of the first bin
    where the count so far reaches the percent of the total, rounded up to a
    whole reading. It never reads past the exact maximum, which is also what
    a percent falling past the top bin reads, and an empty histogram reads 0
--]]

function Histogram.percentile(self: Self, percent: number): number
	if self._total == 0 then
		return 0
	end

	local rank: number = math.max(math.ceil(percent * self._total / WHOLE), 1)
	local counted: number = 0

	for bin: number, count: number in self._counts do
		counted += count

		if counted >= rank then
			return math.min(bin * self._width, self._max)
		end
	end

	return self._max
end

-- The readings counted, past the top bin's included
function Histogram.count(self: Self): number
	return self._total
end

-- The readings past the top bin's upper edge
function Histogram.overflow(self: Self): number
	return self._over
end

-- The largest reading, exact, or 0 with none counted
function Histogram.max(self: Self): number
	return self._max
end

export type Histogram = Self
type Self = typeof(setmetatable({} :: Fields, Histogram))

return Histogram
