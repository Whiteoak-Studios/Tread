--[[
    A trial on the named upright poses alone. The hands follow the same
    lean and pitch as the shoulders, even below the waist.
--]]

--!strict
type Placer = (any, any, vector, number, number, number) -> ()

-- Reflect about the pivot to move both authored points above the waist
local function reflected(zone: any, twice: vector): any
	return { from = twice - zone.from, to = twice - zone.to, radius = zone.radius }
end

--[[
    After ordinary placement, reflect the rotated points back. A rotation
    about a pivot commutes with negating the offset from that pivot. The
    flat prone pose and the control have no hands below the pivot.
--]]

local function follow(place: Placer, source: any, into: any, feet: vector, yaw: number, lean: number, pitch: number)
	place(source, into, feet, yaw, lean, pitch)
	local left: any = source.zones.leftHand
	local right: any = source.zones.rightHand
	if not left or left.from.y == source.waist then
		return
	end

	local twice: vector = vector.create(0, 2 * source.waist, 0)
	local hands: any = {
		body = reflected(left, twice),
		zones = { rightHand = reflected(right, twice) },
		waist = source.waist,
		bend = source.bend,
	}

	local placed: any = { body = into.zones.leftHand, zones = { rightHand = into.zones.rightHand } }
	place(hands, placed, vector.zero, yaw, lean, pitch)

	for _, zone: any in { placed.body, placed.zones.rightHand } do
		zone.from = feet + (twice - zone.from)
		zone.to = feet + (twice - zone.to)
	end
end

return follow
