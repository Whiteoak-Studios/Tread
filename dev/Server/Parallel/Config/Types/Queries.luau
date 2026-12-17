--[[
    The step-in-parallel probe's query types: the comparisons' tallies, and
    the functions each of its files defines, one part per file, with the
    table the module returns, their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local State = require(ReplicatedStorage.Packages.Tread.Step.State)

type Collision = State.Collision

-- One kind's comparison of two runs' results
export type Tally = {
	kind: string,
	queries: number,
	differing: number, -- Queries with any value off in its bits, those one side doesn't hold included
	signOnly: number, -- Of those, the ones off only in the sign of a zero
	missing: number, -- Queries one side's results don't hold
	hits: number, -- Queries whose result on our side has an index other than 0
	first: string?, -- The first difference: its query, its value and both sides' bits
}

-- The comparison of two runs' overlap answers
export type OverlapTally = {
	boxes: number,
	differing: number, -- Boxes answered differently, those one side doesn't hold included
	overlapping: number, -- Boxes our side answered 1
	missing: number, -- Boxes one side's answers don't hold
	first: string?,
}

export type Own = {
	slots: (parts: { BasePart }, count: number, seed: number) -> { BasePart },
	indexOf: (parts: { BasePart }) -> { [Instance]: number },
	plan: (slots: { BasePart }, hull: Vector3, radii: { number }, seed: number) -> buffer,
	cast: (plan: buffer, hull: Vector3, collision: Collision, index: { [Instance]: number }) -> buffer,
	boxes: (slots: { BasePart }, hull: Vector3, count: number, seed: number) -> buffer,
	overlaps: (boxes: buffer, overlap: (center: vector, size: vector) -> boolean) -> buffer,
	hash: (stream: buffer) -> number,
}

export type Compare = {
	compare: (plan: buffer, ours: buffer, theirs: buffer) -> { Tally },
	compareOverlaps: (ours: buffer, theirs: buffer) -> OverlapTally,
}

export type Queries = {
	slots: index<Own, "slots">,
	indexOf: index<Own, "indexOf">,
	plan: index<Own, "plan">,
	cast: index<Own, "cast">,
	boxes: index<Own, "boxes">,
	overlaps: index<Own, "overlaps">,
	hash: index<Own, "hash">,
	compare: index<Compare, "compare">,
	compareOverlaps: index<Compare, "compareOverlaps">,
}

return {}
