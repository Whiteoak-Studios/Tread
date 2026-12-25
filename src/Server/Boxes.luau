--[[
    Verdict memory's kept boxes: a Block part's box written as f32s, and
    whether a segment crosses one shrunk by INSET from an origin outside it
--]]

--!strict
--!native
local AXIS_BYTES: number = 4 -- An f32, which holds a vector's component exactly
local BOX_BYTES: number = 15 * AXIS_BYTES -- A box's center, right, up and look axes and half-size
local AXES_AT: number = 3 * AXIS_BYTES -- Where a box's axes start, each three f32s
local HALVES_AT: number = 12 * AXIS_BYTES -- And its half-size along each of them

-- How far a kept box is shrunk, and how far its origin must sit outside it, past the f32 rounding of positions and
-- axes at the play bound, so a segment the test passes meets the part on the engine too
local INSET: number = 1 / 64

local Boxes = {
	BOX_BYTES = BOX_BYTES,
	INSET = INSET, -- Which the dev place's box check grazes
}

--[[
    The part a ray met when it is a Part whose Shape is Block, the one
    shape a box holds exactly, else nil
--]]

function Boxes.blocker(met: Instance): Part?
	if met:IsA("Part") and (met :: Part).Shape == Enum.PartType.Block then
		return met :: Part
	end

	return nil
end

--[[
    Writes a Block part's box at a byte offset as f32s: its center, its
    right, up and look axes, and its half-size along each
--]]

function Boxes.writeBox(into: buffer, at: number, part: Part)
	local cframe: CFrame = part.CFrame
	local half: Vector3 = part.Size / 2
	local center: Vector3 = cframe.Position
	local right: Vector3 = cframe.RightVector
	local up: Vector3 = cframe.UpVector
	local look: Vector3 = cframe.LookVector

	buffer.writef32(into, at, center.X)
	buffer.writef32(into, at + AXIS_BYTES, center.Y)
	buffer.writef32(into, at + 2 * AXIS_BYTES, center.Z)
	buffer.writef32(into, at + AXES_AT, right.X)
	buffer.writef32(into, at + AXES_AT + AXIS_BYTES, right.Y)
	buffer.writef32(into, at + AXES_AT + 2 * AXIS_BYTES, right.Z)
	buffer.writef32(into, at + AXES_AT + 3 * AXIS_BYTES, up.X)
	buffer.writef32(into, at + AXES_AT + 4 * AXIS_BYTES, up.Y)
	buffer.writef32(into, at + AXES_AT + 5 * AXIS_BYTES, up.Z)
	buffer.writef32(into, at + AXES_AT + 6 * AXIS_BYTES, look.X)
	buffer.writef32(into, at + AXES_AT + 7 * AXIS_BYTES, look.Y)
	buffer.writef32(into, at + AXES_AT + 8 * AXIS_BYTES, look.Z)
	buffer.writef32(into, at + HALVES_AT, half.X)
	buffer.writef32(into, at + HALVES_AT + AXIS_BYTES, half.Y)
	buffer.writef32(into, at + HALVES_AT + 2 * AXIS_BYTES, half.Z)
end

--[[
    Whether the segment from origin to finish crosses the box at a byte
    offset shrunk by INSET on every side, from an origin outside the box
    grown by INSET, so the engine's ray along that segment meets the part
    the box was read from, while it stands as it did then. A segment with
    any part not finite never crosses
--]]

function Boxes.crosses(boxes: buffer, at: number, origin: vector, finish: vector): boolean
	local fromX: number = origin.x - buffer.readf32(boxes, at)
	local fromY: number = origin.y - buffer.readf32(boxes, at + AXIS_BYTES)
	local fromZ: number = origin.z - buffer.readf32(boxes, at + 2 * AXIS_BYTES)
	local moveX: number = finish.x - origin.x
	local moveY: number = finish.y - origin.y
	local moveZ: number = finish.z - origin.z
	local enter: number = 0
	local leave: number = 1
	local outside: boolean = false

	-- Each axis's slab, the segment's share inside it narrowing the share inside them all
	for axis: number = 0, 2 do
		local axisAt: number = at + AXES_AT + axis * 3 * AXIS_BYTES
		local x: number = buffer.readf32(boxes, axisAt)
		local y: number = buffer.readf32(boxes, axisAt + AXIS_BYTES)
		local z: number = buffer.readf32(boxes, axisAt + 2 * AXIS_BYTES)
		local half: number = buffer.readf32(boxes, at + HALVES_AT + axis * AXIS_BYTES)
		local inner: number = half - INSET
		local from: number = fromX * x + fromY * y + fromZ * z
		local move: number = moveX * x + moveY * y + moveZ * z

		-- A NaN or infinite end or origin leaves every axis's move NaN or infinite, which no slab settles, so the
		-- engine gets the ray as it does with memory off
		if not (math.abs(move) < math.huge) then
			return false
		end

		if inner < 0 then
			return false
		elseif math.abs(from) > half + INSET then
			outside = true
		end

		if move == 0 then
			if math.abs(from) > inner then
				return false
			end
		else
			local near: number = (-inner - from) / move
			local far: number = (inner - from) / move
			if near > far then
				near, far = far, near
			end

			enter = math.max(enter, near)
			leave = math.min(leave, far)

			if enter > leave then
				return false
			end
		end
	end

	return outside
end

return Boxes
