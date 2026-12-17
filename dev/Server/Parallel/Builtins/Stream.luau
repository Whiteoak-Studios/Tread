--[[
    The B2 battery's stream: the values a run writes, the sections run so
    far and the generator's state, and one section's records run into it
--]]

--!strict
--!native
local SEED: number = 88675123 -- Where the input generator starts, the same in every VM
local SALT_SHIFT: number = 20 -- Each section reseeds with its number in high bits, so one that fails moves no other

-- A section as it ran, before the stream is packed and hashed
export type Entry = {
	name: string,
	width: number,
	records: number,
	first: number, -- The stream index of its first value, from 0
	failure: string?,
}

-- One call's battery: the stream, the sections so far and the generator's state
export type Battery = {
	values: { number },
	entries: { Entry },
	state: number,
}

local Stream = {
	SEED = SEED,
}

-- One value onto the end of the stream
local function push(battery: Battery, value: number)
	table.insert(battery.values, value)
end

Stream.push = push

--[[
    Runs one section's records into the stream. A section that throws, or
    writes the wrong number of values, is filled with zeros instead, so the
    sections after it still line up
--]]

function Stream.section(battery: Battery, name: string, width: number, records: number, fill: (record: number) -> ())
	local values: { number } = battery.values
	local first: number = #values
	battery.state = bit32.bxor(SEED, bit32.lshift(#battery.entries + 1, SALT_SHIFT))

	local ran: boolean, problem: unknown = pcall(function ()
		for record: number = 1, records do
			fill(record)
		end
	end)

	local failure: string? = nil
	if not ran then
		failure = tostring(problem)
	elseif #values ~= first + width * records then
		failure = `wrote {#values - first} values, not {width * records}`
	end

	if failure then
		for index: number = #values, first + 1, -1 do
			values[index] = nil
		end

		for _ = 1, width * records do
			push(battery, 0)
		end
	end

	table.insert(battery.entries, { name = name, width = width, records = records, first = first, failure = failure })
end

-- A vector's three components, in order
function Stream.pushVector(battery: Battery, value: vector)
	push(battery, value.x)
	push(battery, value.y)
	push(battery, value.z)
end

-- A Vector3's three components, in order
function Stream.pushVector3(battery: Battery, value: Vector3)
	push(battery, value.X)
	push(battery, value.Y)
	push(battery, value.Z)
end

-- A CFrame's twelve components, in the order GetComponents gives them
function Stream.pushCFrame(battery: Battery, value: CFrame)
	local x: number, y: number, z: number, r00: number, r01: number, r02: number, r10: number, r11: number, r12: number, r20: number, r21: number, r22: number =
		value:GetComponents()

	push(battery, x)
	push(battery, y)
	push(battery, z)
	push(battery, r00)
	push(battery, r01)
	push(battery, r02)
	push(battery, r10)
	push(battery, r11)
	push(battery, r12)
	push(battery, r20)
	push(battery, r21)
	push(battery, r22)
end

return Stream
