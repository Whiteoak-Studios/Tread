--[[
    The B2 battery's 36 sections in order, each reseeded from its place: the
    lerps, %, the vector library, the Vector3 methods, the CFrame constructors
    and products and a written part's CFrame, over inputs drawn from the seed
--]]

--!strict
--!native
local ServerScriptService = game:GetService("ServerScriptService")

local Bits = require(ServerScriptService.Server.Parallel.Bits)
local Stream = require(script.Parent.Stream)

local LERP_INPUTS: number = 4096 -- Inputs for each lerp and %, where native code may fuse
local SMALL_INPUTS: number = 512
local EXACT_INPUTS: number = 256 -- Inputs for the operations IEEE rounds exactly
local CFRAME_INPUTS: number = 256
local POSITION_LIMIT: number = 8192 -- The play bound in studs
local DIVISOR_LOW: number = 0.001
local DIVISOR_HIGH: number = 360
local SCALE_LIMIT: number = 4
local CLAMP_LIMIT: number = 4096
local ANGLE_LIMIT: number = math.pi
local SKEW: number = 0.01 -- How far each axis of a skewed matrix strays from orthonormal
local MIN_LENGTH: number = 0.001 -- Below this a random direction is replaced by a fixed one

local LOW: vector = vector.create(-CLAMP_LIMIT, -CLAMP_LIMIT, -CLAMP_LIMIT)
local HIGH: vector = vector.create(CLAMP_LIMIT, CLAMP_LIMIT, CLAMP_LIMIT)

-- The stream's writers, bound once so every record calls them as locals
local section = Stream.section
local push = Stream.push
local pushVector = Stream.pushVector
local pushVector3 = Stream.pushVector3
local pushCFrame = Stream.pushCFrame

type Battery = Stream.Battery

local Sections = {}

-- A vector whose components are each drawn from -limit to limit
local function randomVector(battery: Battery, limit: number): vector
	local x: number = Bits.uniform(battery, -limit, limit)
	local y: number = Bits.uniform(battery, -limit, limit)
	local z: number = Bits.uniform(battery, -limit, limit)

	return vector.create(x, y, z)
end

-- The Vector3 with a vector's components
local function toVector3(value: vector): Vector3
	return Vector3.new(value.x, value.y, value.z)
end

-- A drawn direction of length 1, or straight up when the draw is too short to point anywhere
local function randomDirection(battery: Battery): Vector3
	local x: number = Bits.uniform(battery, -1, 1)
	local y: number = Bits.uniform(battery, -1, 1)
	local z: number = Bits.uniform(battery, -1, 1)
	local length: number = math.sqrt(x * x + y * y + z * z)
	if length < MIN_LENGTH then
		return Vector3.yAxis
	end

	return Vector3.new(x / length, y / length, z / length)
end

-- A CFrame at a drawn position, turned by a drawn quaternion scaled to length 1
local function randomCFrame(battery: Battery): CFrame
	local position: Vector3 = toVector3(randomVector(battery, POSITION_LIMIT))
	local qx: number = Bits.uniform(battery, -1, 1)
	local qy: number = Bits.uniform(battery, -1, 1)
	local qz: number = Bits.uniform(battery, -1, 1)
	local qw: number = Bits.uniform(battery, -1, 1)
	local length: number = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if length < MIN_LENGTH then
		return CFrame.new(position)
	end

	return CFrame.new(position.X, position.Y, position.Z, qx / length, qy / length, qz / length, qw / length)
end

-- An axis with each component pushed by a drawn amount of at most SKEW
local function skew(battery: Battery, axis: Vector3): Vector3
	local x: number = Bits.uniform(battery, -SKEW, SKEW)
	local y: number = Bits.uniform(battery, -SKEW, SKEW)
	local z: number = Bits.uniform(battery, -SKEW, SKEW)

	return axis + Vector3.new(x, y, z)
end

-- A rotation whose axes stray from orthonormal, for the engine to straighten
local function skewedCFrame(battery: Battery): CFrame
	local base: CFrame = randomCFrame(battery)
	local right: Vector3 = skew(battery, base.XVector)
	local up: Vector3 = skew(battery, base.YVector)
	local back: Vector3 = skew(battery, base.ZVector)

	return CFrame.fromMatrix(base.Position, right, up, back)
end

--[[
    Draws the inputs the lerp sections share from the battery's state, then
    runs every section into its stream in the battery's order, the two
    Part.CFrame sections writing the part handed in
--]]

function Sections.run(battery: Battery, part: BasePart)
	-- The inputs every lerp section shares, so a built-in and a hand-written lerp meet the same values
	local aValues: { number } = {}
	local bValues: { number } = {}
	local tValues: { number } = {}
	local divisors: { number } = {}
	local scales: { number } = {}
	local uVectors: { vector } = {}
	local vVectors: { vector } = {}

	for index: number = 1, LERP_INPUTS do
		aValues[index] = Bits.uniform(battery, -POSITION_LIMIT, POSITION_LIMIT)
		bValues[index] = Bits.uniform(battery, -POSITION_LIMIT, POSITION_LIMIT)
		tValues[index] = Bits.uniform(battery, 0, 1)
		divisors[index] = Bits.uniform(battery, DIVISOR_LOW, DIVISOR_HIGH)
		scales[index] = Bits.uniform(battery, -SCALE_LIMIT, SCALE_LIMIT)
		uVectors[index] = randomVector(battery, POSITION_LIMIT)
		vVectors[index] = randomVector(battery, POSITION_LIMIT)
	end

	section(battery, "math.lerp", 1, LERP_INPUTS, function (record: number)
		push(battery, math.lerp(aValues[record], bValues[record], tValues[record]))
	end)

	section(battery, "a + (b - a) * t", 1, LERP_INPUTS, function (record: number)
		local a: number = aValues[record]
		push(battery, a + (bValues[record] - a) * tValues[record])
	end)

	section(battery, "a % b", 1, LERP_INPUTS, function (record: number)
		push(battery, aValues[record] % divisors[record])
	end)

	section(battery, "vector.lerp", 3, LERP_INPUTS, function (record: number)
		-- Selene's standard library predates vector.lerp
		-- selene: allow(incorrect_standard_library_use)
		pushVector(battery, vector.lerp(uVectors[record], vVectors[record], tValues[record]))
	end)

	section(battery, "u + (v - u) * t", 3, LERP_INPUTS, function (record: number)
		local u: vector = uVectors[record]
		pushVector(battery, u + (vVectors[record] - u) * tValues[record])
	end)

	section(battery, "vector.magnitude", 1, SMALL_INPUTS, function (record: number)
		push(battery, vector.magnitude(uVectors[record]))
	end)

	section(battery, "vector.normalize", 3, SMALL_INPUTS, function (record: number)
		pushVector(battery, vector.normalize(uVectors[record]))
	end)

	section(battery, "vector.dot", 1, SMALL_INPUTS, function (record: number)
		push(battery, vector.dot(uVectors[record], vVectors[record]))
	end)

	section(battery, "vector.cross", 3, SMALL_INPUTS, function (record: number)
		pushVector(battery, vector.cross(uVectors[record], vVectors[record]))
	end)

	section(battery, "vector.angle", 1, SMALL_INPUTS, function (record: number)
		push(battery, vector.angle(uVectors[record], vVectors[record]))
	end)

	section(battery, "vector.floor, ceil, abs, sign", 12, EXACT_INPUTS, function (record: number)
		local u: vector = uVectors[record] / scales[record]
		pushVector(battery, vector.floor(u))
		pushVector(battery, vector.ceil(u))
		pushVector(battery, vector.abs(u))
		pushVector(battery, vector.sign(u))
	end)

	section(battery, "vector.clamp, max, min", 9, EXACT_INPUTS, function (record: number)
		pushVector(battery, vector.clamp(uVectors[record], LOW, HIGH))
		pushVector(battery, vector.max(uVectors[record], vVectors[record]))
		pushVector(battery, vector.min(uVectors[record], vVectors[record]))
	end)

	section(battery, "vector operators", 18, SMALL_INPUTS, function (record: number)
		local u: vector = uVectors[record]
		local v: vector = vVectors[record]
		local s: number = scales[record]
		pushVector(battery, u + v)
		pushVector(battery, u - v)
		pushVector(battery, u * v)
		pushVector(battery, u / v)
		pushVector(battery, u * s)
		pushVector(battery, u / s)
	end)

	section(battery, "Vector3:Lerp", 3, LERP_INPUTS, function (record: number)
		pushVector3(battery, toVector3(uVectors[record]):Lerp(toVector3(vVectors[record]), tValues[record]))
	end)

	section(battery, "U + (V - U) * t", 3, LERP_INPUTS, function (record: number)
		local u: Vector3 = toVector3(uVectors[record])
		pushVector3(battery, u + (toVector3(vVectors[record]) - u) * tValues[record])
	end)

	section(battery, "Vector3.Magnitude", 1, SMALL_INPUTS, function (record: number)
		push(battery, toVector3(uVectors[record]).Magnitude)
	end)

	section(battery, "Vector3.Unit", 3, SMALL_INPUTS, function (record: number)
		pushVector3(battery, toVector3(uVectors[record]).Unit)
	end)

	section(battery, "Vector3:Dot", 1, SMALL_INPUTS, function (record: number)
		push(battery, toVector3(uVectors[record]):Dot(toVector3(vVectors[record])))
	end)

	section(battery, "Vector3:Cross", 3, SMALL_INPUTS, function (record: number)
		pushVector3(battery, toVector3(uVectors[record]):Cross(toVector3(vVectors[record])))
	end)

	section(battery, "Vector3:Angle", 1, SMALL_INPUTS, function (record: number)
		push(battery, toVector3(uVectors[record]):Angle(toVector3(vVectors[record])))
	end)

	section(battery, "Vector3:Floor, Ceil, Abs, Sign", 12, EXACT_INPUTS, function (record: number)
		local u: Vector3 = toVector3(uVectors[record]) / scales[record]
		pushVector3(battery, u:Floor())
		pushVector3(battery, u:Ceil())
		pushVector3(battery, u:Abs())
		pushVector3(battery, u:Sign())
	end)

	section(battery, "Vector3:Max, Min", 6, EXACT_INPUTS, function (record: number)
		local u: Vector3 = toVector3(uVectors[record])
		local v: Vector3 = toVector3(vVectors[record])
		pushVector3(battery, u:Max(v))
		pushVector3(battery, u:Min(v))
	end)

	section(battery, "Vector3 operators", 18, SMALL_INPUTS, function (record: number)
		local u: Vector3 = toVector3(uVectors[record])
		local v: Vector3 = toVector3(vVectors[record])
		local s: number = scales[record]
		pushVector3(battery, u + v)
		pushVector3(battery, u - v)
		pushVector3(battery, u * v)
		pushVector3(battery, u / v)
		pushVector3(battery, u * s)
		pushVector3(battery, u / s)
	end)

	section(battery, "CFrame.new with a quaternion", 12, CFRAME_INPUTS, function ()
		pushCFrame(battery, randomCFrame(battery))
	end)

	section(battery, "CFrame.Angles", 12, CFRAME_INPUTS, function ()
		local x: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		local y: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		local z: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		pushCFrame(battery, CFrame.Angles(x, y, z))
	end)

	section(battery, "CFrame.fromOrientation", 12, CFRAME_INPUTS, function ()
		local x: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		local y: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		local z: number = Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)
		pushCFrame(battery, CFrame.fromOrientation(x, y, z))
	end)

	section(battery, "CFrame.fromAxisAngle", 12, CFRAME_INPUTS, function ()
		local axis: Vector3 = randomDirection(battery)
		pushCFrame(battery, CFrame.fromAxisAngle(axis, Bits.uniform(battery, -ANGLE_LIMIT, ANGLE_LIMIT)))
	end)

	section(battery, "CFrame.lookAt", 12, CFRAME_INPUTS, function ()
		local position: Vector3 = toVector3(randomVector(battery, POSITION_LIMIT))
		pushCFrame(battery, CFrame.lookAt(position, position + randomDirection(battery)))
	end)

	section(battery, "CFrame.lookAlong", 12, CFRAME_INPUTS, function ()
		local position: Vector3 = toVector3(randomVector(battery, POSITION_LIMIT))
		pushCFrame(battery, CFrame.lookAlong(position, randomDirection(battery)))
	end)

	section(battery, "CFrame.fromMatrix", 12, CFRAME_INPUTS, function ()
		pushCFrame(battery, skewedCFrame(battery))
	end)

	section(battery, "CFrame * Vector3", 3, CFRAME_INPUTS, function ()
		local frame: CFrame = randomCFrame(battery)
		pushVector3(battery, frame * toVector3(randomVector(battery, POSITION_LIMIT)))
	end)

	section(battery, "CFrame * CFrame", 12, CFRAME_INPUTS, function ()
		local left: CFrame = randomCFrame(battery)
		pushCFrame(battery, left * randomCFrame(battery))
	end)

	section(battery, "CFrame:Inverse", 12, CFRAME_INPUTS, function ()
		pushCFrame(battery, randomCFrame(battery):Inverse())
	end)

	section(battery, "CFrame:Orthonormalize", 12, CFRAME_INPUTS, function ()
		pushCFrame(battery, skewedCFrame(battery):Orthonormalize())
	end)

	-- The caller's part: these show what writing a part's CFrame does to the components
	section(battery, "Part.CFrame written", 12, CFRAME_INPUTS, function ()
		part.CFrame = randomCFrame(battery)
		pushCFrame(battery, part.CFrame)
	end)

	section(battery, "Part.CFrame written skewed", 12, CFRAME_INPUTS, function ()
		part.CFrame = skewedCFrame(battery)
		pushCFrame(battery, part.CFrame)
	end)
end

return Sections
