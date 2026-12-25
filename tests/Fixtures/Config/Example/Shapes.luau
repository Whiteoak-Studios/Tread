--[[
    The approved example's stand-in hit shapes for each posture, built fresh
    on every call, each a capsule in the character's own space
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Packages.Tread.Config)

type Shape = Config.Shape

-- A posture's body capsule, its zones by name, and the height a lean tilts the upper body about
type Posture = {
	body: Shape,
	zones: { [string]: Shape },
	waist: number,
}

--[[
    A capsule in the character's own space, from one point to another
--]]

local function capsule(from: Vector3, to: Vector3, radius: number): Shape
	return { from = from, to = to, radius = radius }
end

return function (): { Stand: Posture, Crouch: Posture, Downed: Posture }
	return {
		Stand = {
			body = capsule(Vector3.new(0, 1, 0), Vector3.new(0, 4, 0), 1.4),
			zones = {
				head = capsule(Vector3.new(0, 4.3, 0), Vector3.new(0, 4.7, 0), 0.5),
				chest = capsule(Vector3.new(0, 2.9, 0), Vector3.new(0, 3.9, 0), 0.9),
				legs = capsule(Vector3.new(0, 0.4, 0), Vector3.new(0, 2, 0), 0.7),
			},
			waist = 2.5,
		},

		Crouch = {
			body = capsule(Vector3.new(0, 0.9, 0), Vector3.new(0, 2.3, 0), 1.3),
			zones = {
				head = capsule(Vector3.new(0, 2.6, 0), Vector3.new(0, 2.9, 0), 0.5),
				chest = capsule(Vector3.new(0, 1.7, 0), Vector3.new(0, 2.4, 0), 0.9),
				legs = capsule(Vector3.new(0, 0.4, 0), Vector3.new(0, 1.5, 0), 0.7),
			},
			waist = 1.5,
		},

		Downed = {
			body = capsule(Vector3.new(0, 0.6, 1.6), Vector3.new(0, 0.6, -1.6), 0.8),
			zones = {
				head = capsule(Vector3.new(0, 0.6, -2.2), Vector3.new(0, 0.6, -2.5), 0.5),
				chest = capsule(Vector3.new(0, 0.6, -0.6), Vector3.new(0, 0.6, -1.6), 0.8),
				legs = capsule(Vector3.new(0, 0.6, 0.4), Vector3.new(0, 0.6, 2.2), 0.6),
			},
			waist = 0.6,
		},
	}
end
