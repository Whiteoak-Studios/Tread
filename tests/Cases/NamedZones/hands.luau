--[[
    Applying the shoulder transform to a crouching hand can move its end
    outside the original broad shape. The revised bound saves that shot.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local Harness = require("../../Fixtures/DevShared/Harness")
local Mount = require("../../Fixtures/DevShots/Mount")
local ZoneReads = require("../../Trials/ZoneReads")
local Zones = require("../../Trials/Zones")

local Vector3: any = roblox.Vector3
local SHAPES: string = "src/Step/Shapes.luau"
local LEAN: number = 30
local STEEP: number = math.rad(80)
local JUST_INSIDE: number = 0.003
local REACH: number = 1
local CLOSE: number = 0.00001

local function point(value: vector): any
	return Vector3.new(value.x, value.y, value.z)
end

local function cross(shape: any): any
	return { from = point(shape.from), to = point(shape.to), radius = shape.radius }
end

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	local shots: any = Mount.new({ hitShapes = control }).Ballistics
	local shapes: any = Environment.load(SHAPES)
	ZoneReads.attach(shapes)

	for _, allowance: number in { Zones.narrow, Zones.wide } do
		local before: any = Zones.new(Vector3, control, allowance)
		local after: any = ZoneReads.attached(control, allowance)
		local raw: any = after.Crouch
		local placed: any = shapes.cross(raw)
		shapes.place(shapes.cross(raw, after.bend), placed, vector.zero, 0, LEAN, STEEP)
		local body: any = cross(placed.body)
		local zones: any = {}
		for name: string, shape: any in placed.zones do
			zones[name] = cross(shape)
		end

		local pivot: any = Vector3.new(0, raw.waist, 0)
		local turn: any = roblox.CFrame.Angles(math.rad(after.bend), 0, -math.rad(LEAN))
		local count: number = 0
		for _, name in { "leftHand", "rightHand" } do
			local hand: any = zones[name]
			for _, key in { "from", "to" } do
				local at: any = hand[key]
				local target: any = pivot + turn * (raw.zones[name][key] - pivot)
				if (target - at).Magnitude > CLOSE then
					return false, `The attached {name} did not follow the arm`
				end
				if ZoneReads.margin(body, at, hand.radius) < body.radius - before.Crouch.body.radius then
					local axis: any = body.to - body.from
					local projected: number = math.clamp((at - body.from):Dot(axis) / axis:Dot(axis), 0, 1)
					local unit: any = (at - body.from - axis * projected).Unit
					local start: any = at + unit * (hand.radius - JUST_INSIDE)
					local wrong: any = table.clone(body)
					wrong.radius = before.Crouch.body.radius
					if
						shots.zone(start, unit, REACH, wrong, zones)
						or shots.zone(start, unit, REACH, body, zones) ~= name
					then
						return false, `The corrected bound did not recover a lost {name} hit`
					end
					count += 1
				end
			end
		end
		if count == 0 then
			return false, "The failing control clipped no hand"
		end
	end

	return true, nil
end
