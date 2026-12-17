--[[
    The step-in-parallel probe's records, all f64s: each kind's number and
    name, the width and fields of a query, a result, a box and an overlap
    answer, and the values a result or an answer records
--]]

--!strict
--!native
local VALUE_BYTES: number = 8 -- Every record is f64s

local Layout = {
	KINDS = { "ray", "sweep", "sphere", "rest" }, -- Each kind's name at its number
	RAY = 1, -- Each kind's number, its place in KINDS
	SWEEP = 2,
	SPHERE = 3,
	REST = 4,
	VALUE_BYTES = VALUE_BYTES,
	PLAN_WIDTH = 8, -- A query's values: its kind's number, origin, direction and sphere radius
	ORIGIN = 1, -- Each field's place in its record, from 0
	DIRECTION = 4,
	RADIUS = 7,
	RESULT_WIDTH = 9, -- A result's values: the hit's index, position, normal, distance and material's Value
	DISTANCE = 7,
	BOX_WIDTH = 6, -- A box's values: its center and size
	SIZE = 3,
	OVERLAP_WIDTH = 1, -- An overlap answer's value
	MISSED = 0, -- The index a miss records
	OUTSIDE = -1, -- The index of a hit on terrain, on no instance or on a part the index leaves out
	FOUND = 1, -- The index field of a rest that found a height, and the answer of a box that overlapped
	UNUSED = 0, -- What a record holds in a field its kind leaves unused
	RESULT_FIELDS = {
		"index",
		"position.x",
		"position.y",
		"position.z",
		"normal.x",
		"normal.y",
		"normal.z",
		"distance",
		"material",
	},
}

-- How many whole records a stream holds
function Layout.held(stream: buffer, width: number): number
	return buffer.len(stream) // (width * VALUE_BYTES)
end

return Layout
