--[[
    The walk that checks a value against its spec key by key, what each
    kind of value accepts and a refusal says of it, and the sorted keys and
    full paths the checks and the hash share
--]]

--!strict
local Constants = require(script.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Step.Math)
local Specs = require(script.Parent.Specs)

-- The highest eye height or mantle height OwnerState's u8 holds
local EYE_LIMIT: number = (2 ^ Constants.EYE_BITS - 1) * Constants.EYE_QUANTUM
local VELOCITY_LIMIT: number = Constants.VELOCITY_LIMIT
local SLOTS: number = Constants.SLOTS
local STRAIGHT_DOWN: number = 90 -- Degrees below level a look points straight down at
local UPRIGHT: number = 90 -- Degrees from level an aim pitch reaches at most, straight up or down
local HALF_TURN: number = 180 -- Degrees a view cone's half-angle reaches at most, every direction
local LYING_RAYS: number = Constants.LYING_RAYS -- The rays anti-ESP's sleeper or body pair test has
local MAX_CROWD: number = Constants.MAX_CROWD -- The largest crowd cap the relay takes

local OPTIONAL: string = Specs.OPTIONAL
local ANY: string = Specs.ANY

-- What a refusal says each kind of value a spec names should have been
local EXPECTED: { [string]: string } = {
	number = "a number",
	positive = "a number above 0",
	nonNegative = "a number of 0 or more",
	ratio = "a number from 0 to 1",
	scale = "a number above 0 and at most 1",
	whole = "a whole number of 0 or more",
	count = "a whole number of 1 or more",
	burst = "a number of 1 or more, since each message takes a whole token",
	reserve = `a whole number from 0 to {SLOTS}`,
	speed = `a speed above 0 that rounds to OwnerState's precision below {VELOCITY_LIMIT} studs/s, which its i16 holds`,
	height = `a height above 0 that rounds to OwnerState's precision at most {EYE_LIMIT} studs, which its u8 holds`,
	drop = `a number of degrees above 0 and below {STRAIGHT_DOWN}`,
	cone = `a half-angle in degrees above 0 and at most {HALF_TURN}`,
	bend = `a number of degrees above 0 and at most {UPRIGHT}`,
	incline = `a number of degrees from 0 to {UPRIGHT}`,
	crowd = `a whole number from 1 to {MAX_CROWD}`,
	lyingRays = `a whole number from 1 to {LYING_RAYS}, the rays a sleeper's or body's test has`,
	boolean = "true or false",
	["function"] = "a function",
	vector = "a Vector3",
	color = "a Color3",
	string = "a string",
	list = "a table",
	instance = "an Instance",
	model = "a Model",
	animation = "an Animation",
}

type Spec = Specs.Spec

local Walk = {
	EXPECTED = EXPECTED, -- Read by the checks whose refusals name a kind
}

-- Says what a game gave, as a refusal names it
local function describe(value: any): string
	local kind: string = typeof(value)

	if kind == "string" then
		return `"{value}"`
	elseif kind == "Instance" then
		return `the {value.ClassName} {value:GetFullName()}`
	elseif kind == "number" or kind == "boolean" or kind == "nil" then
		return tostring(value)
	end

	return `a {kind}`
end

--[[
    Errors naming a key by its full path, with what it expected and what
    the game gave
--]]

function Walk.refuse(path: string, expected: string, value: any)
	error(`{path} expected {expected}, and got {describe(value)}`, 0)
end

-- Orders keys numbers first and strings second, each by value, and any other by its text
local function before(a: any, b: any): boolean
	local aType: string, bType: string = type(a), type(b)

	if aType ~= bType then
		return aType < bType
	elseif aType == "number" or aType == "string" then
		return a < b
	end

	return tostring(a) < tostring(b)
end

--[[
    A table's keys in before's order, so the walk, the checks and the hash
    each meet a table's keys in one order however the table was built
--]]

function Walk.sortedKeys(source: { [any]: any }): { any }
	local keys: { any } = {}

	for key in source do
		table.insert(keys, key)
	end

	table.sort(keys, before)

	return keys
end

--[[
    A key's full path from its table's: a name after a dot, any other key
    in brackets
--]]

function Walk.join(path: string, key: any): string
	if type(key) == "string" then
		return `{path}.{key}`
	end

	return `{path}[{tostring(key)}]`
end

--[[
    Whether a value is of the kind a spec names: a boolean, a function, a
    Vector3, a string, a table, an Instance of a class, or a finite number
    in the kind's range
--]]

local function accepts(kind: string, value: any): boolean
	if kind == "boolean" then
		return type(value) == "boolean"
	elseif kind == "function" then
		return type(value) == "function"
	elseif kind == "vector" then
		return typeof(value) == "Vector3"
	elseif kind == "color" then
		return typeof(value) == "Color3"
	elseif kind == "string" then
		return type(value) == "string"
	elseif kind == "list" then
		return type(value) == "table"
	elseif kind == "instance" then
		return typeof(value) == "Instance"
	elseif kind == "model" then
		return typeof(value) == "Instance" and (value :: Instance):IsA("Model")
	elseif kind == "animation" then
		return typeof(value) == "Instance" and (value :: Instance):IsA("Animation")
	end

	-- Every other kind is a number, and none takes NaN or an infinity
	if not Math.finite(value) then
		return false
	end

	if kind == "number" then
		return true
	elseif kind == "positive" then
		return value > 0
	elseif kind == "nonNegative" then
		return value >= 0
	elseif kind == "ratio" then
		return value >= 0 and value <= 1
	elseif kind == "scale" then
		return value > 0 and value <= 1
	elseif kind == "whole" then
		return value >= 0 and value % 1 == 0
	elseif kind == "count" then
		return value >= 1 and value % 1 == 0
	elseif kind == "burst" then
		return value >= 1
	elseif kind == "reserve" then
		return value >= 0 and value <= SLOTS and value % 1 == 0
	elseif kind == "speed" then
		-- The step's quantizers round with no clamp, so each speed must round to a value the wire holds
		return value > 0 and Math.quantizeVelocity(value) < VELOCITY_LIMIT
	elseif kind == "height" then
		return value > 0 and Math.quantizeEye(value) <= EYE_LIMIT
	elseif kind == "drop" then
		return value > 0 and value < STRAIGHT_DOWN
	elseif kind == "cone" then
		return value > 0 and value <= HALF_TURN
	elseif kind == "bend" then
		return value > 0 and value <= UPRIGHT
	elseif kind == "incline" then
		return value >= 0 and value <= UPRIGHT
	elseif kind == "crowd" then
		return value >= 1 and value <= MAX_CROWD and value % 1 == 0
	elseif kind == "lyingRays" then
		return value >= 1 and value <= LYING_RAYS and value % 1 == 0
	end

	return false
end

--[[
    Checks a value against its spec, a table key by key in sorted order and
    then every key the spec doesn't name, which takes the spec under ANY or
    is refused as no key Tread reads
--]]

function Walk.check(spec: Spec, value: any, path: string)
	if type(spec) == "string" then
		local expected: string? = EXPECTED[spec]
		if expected == nil then
			error(`Config's specs name {spec}, which is no kind of value it checks`)
		elseif not accepts(spec, value) then
			Walk.refuse(path, expected, value)
		end

		return
	end

	if type(value) ~= "table" then
		Walk.refuse(path, "a table", value)
	end

	local named: { [any]: boolean } = {}

	for _, name: string in Walk.sortedKeys(spec) do
		if name == ANY then
			continue
		end

		local optional: boolean = string.sub(name, -1) == OPTIONAL
		local key: string = optional and string.sub(name, 1, -2) or name
		local inner: any = value[key]
		named[key] = true

		if inner ~= nil or not optional then
			Walk.check(spec[name], inner, Walk.join(path, key))
		end
	end

	local rest: Spec? = spec[ANY]

	for _, key: any in Walk.sortedKeys(value) do
		if named[key] then
			continue
		end

		if rest == nil then
			Walk.refuse(Walk.join(path, key), "no value, since Tread reads no such key", value[key])
		else
			Walk.check(rest, value[key], Walk.join(path, key))
		end
	end
end

return Walk
