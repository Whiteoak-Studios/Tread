--[[
    Replays directed aim segments. A first-hit box can settle later
    blocked rays in this call. A hint changes only the order of casts.
    Neither path settles a grant or changes the live schedule.
--]]

--!strict
--!native
export type Context = {
	viewer: number,
	viewerLife: number,
	target: number,
	targetLife: number,
	revision: number,
	aim: string,
	custom: boolean,
	current: (() -> boolean)?,
	opaque: ((Part) -> boolean)?,
}

export type Metrics = {
	casts: number,
	proofs: number,
	fallbacks: number,
	first: number,
	clear: number,
	unavailable: boolean,
	stale: boolean,
}

type Query = (vector, vector, boolean) -> (Instance | boolean)?
type Hint = {
	viewerLife: number,
	targetLife: number,
	revision: number,
	aim: string,
	count: number,
	index: number,
}
type Boxes = {
	BOX_BYTES: number,
	blocker: (Instance) -> Part?,
	writeBox: (buffer, number, Part) -> (),
	crosses: (buffer, number, vector, vector) -> boolean,
}
type Trial = {
	_boxes: Boxes,
	_scratch: buffer,
	_hints: { [number]: { [number]: Hint } },
	test: (Trial, string, Context, { vector }, { vector }, number, Query) -> (boolean?, Metrics),
}

local Adaptive = {}

-- The first hit already passed the ray filter. A logical proxy may be visually transparent.
local function eligible(boxes: Boxes, part: Part, opaque: ((Part) -> boolean)?): boolean
	if not (part.Parent and part.Anchored and part.CanQuery and boxes.blocker(part)) then
		return false
	end

	if opaque then
		return opaque(part)
	end

	return part.Transparency == 0
end

--[[
    Revise geometry, filters or policy together in the caller's context.
    A custom provider can fail even on a segment that meets a wall, so
    keep every cast and its order on that path.
--]]

function Adaptive.test(
	self: Trial,
	mode: string,
	context: Context,
	origins: { vector },
	ends: { vector },
	count: number,
	query: Query
): (boolean?, Metrics)
	assert(mode == "current" or mode == "proof" or mode == "hint" or mode == "both", "Unknown visibility trial")
	local viewer: number, target: number = context.viewer, context.target
	local viewerLife: number, targetLife: number = context.viewerLife, context.targetLife
	local revision: number, aim: string = context.revision, context.aim
	local current, opaque = context.current, context.opaque
	local custom: boolean = context.custom
	local proof: boolean = custom == false and (mode == "proof" or mode == "both")
	local hints: { [number]: Hint }? = nil
	local first: number = 1

	if mode == "hint" or mode == "both" then
		local row: { [number]: Hint } = self._hints[viewer] or {}
		self._hints[viewer] = row
		local hint: Hint? = row[target]
		row[target] = nil
		if custom == false then
			hints = row
			if
				hint
				and hint.viewerLife == viewerLife
				and hint.targetLife == targetLife
				and hint.revision == revision
				and hint.aim == aim
				and hint.count == count
			then
				first = hint.index
			end
		end
	end

	local metrics: Metrics = {
		casts = 0,
		proofs = 0,
		fallbacks = 0,
		first = 0,
		clear = 0,
		unavailable = false,
		stale = false,
	}
	local boxes: Boxes, scratch: buffer = self._boxes, self._scratch
	local part: Part? = nil
	local frame: CFrame? = nil
	local size: Vector3? = nil

	local function valid(): boolean
		return (not current or current())
			and context.revision == revision
			and context.viewer == viewer
			and context.target == target
			and context.viewerLife == viewerLife
			and context.targetLife == targetLife
			and context.aim == aim
			and context.custom == custom
			and context.opaque == opaque
			and context.current == current
	end

	if not valid() then
		metrics.stale = true
		return nil, metrics
	end

	for step: number = 1, count do
		local index: number = step == 1 and first or step <= first and step - 1 or step
		local origin: vector, finish: vector = origins[index], ends[index]
		local blocker: Part? = part
		if blocker and boxes.crosses(scratch, 0, origin, finish) then
			metrics.proofs += 1
			continue
		end

		if step == 1 then
			metrics.first = index
		elseif mode == "proof" or mode == "both" then
			metrics.fallbacks += 1
		end

		local inspect: boolean = proof and step == 1
		metrics.casts += 1
		local ok: boolean, hit: any = pcall(query, origin, finish - origin, inspect)
		if not valid() then
			metrics.stale = true
			return nil, metrics
		elseif
			blocker and (blocker.CFrame ~= frame or blocker.Size ~= size or not eligible(boxes, blocker, opaque))
		then
			metrics.stale = true
			return nil, metrics
		elseif not ok or (type(hit) ~= "boolean" and typeof(hit) ~= "Instance") then
			metrics.unavailable = true
			return nil, metrics
		elseif hit == false then
			metrics.clear = index
			if hints then
				hints[target] = {
					viewerLife = viewerLife,
					targetLife = targetLife,
					revision = revision,
					aim = aim,
					count = count,
					index = index,
				}
			end

			return true, metrics
		elseif inspect and typeof(hit) == "Instance" then
			local candidate: Part? = boxes.blocker(hit)
			if candidate and eligible(boxes, candidate, opaque) then
				part, frame, size = candidate, candidate.CFrame, candidate.Size
				boxes.writeBox(scratch, 0, candidate)
			end
		end
	end

	if not valid() then
		metrics.stale = true
		return nil, metrics
	end

	return false, metrics
end

--[[
    One scratch buffer per serial replay context. The existence of a
    usable box is local to test, even when a later pair shares a slot.
--]]

function Adaptive.new(boxes: Boxes): Trial
	return {
		_boxes = boxes,
		_scratch = buffer.create(boxes.BOX_BYTES),
		_hints = {},
		test = Adaptive.test,
	}
end

return Adaptive
