--[[
    AntiEsp.start's refusal of more aim points than a player pair's test has
    names the line that called it, for each posture
--]]

--!strict
local Environment = require("../../Environment")

local ANTI_ESP: string = "src/Server/AntiEsp.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local POSTURES: { string } = { "Stand", "Crouch", "Downed" }

--[[
    A ray check that meets nothing, for the starts refused
--]]

local function blocked(_: vector, _: vector): boolean
	return false
end

return function (): (boolean, string | nil)
	local AntiEsp: any = Environment.load(ANTI_ESP)
	local Example: any = Environment.load(EXAMPLE)
	local settings: any = { shared = Example.shared(), server = Example.server() }

	-- The start, its one statement on the line after its function opens
	local start: () -> () = function ()
		AntiEsp.start(settings, {}, {}, blocked)
	end

	-- A seventh point in each posture's list, taken away again before the next
	for _, posture: string in POSTURES do
		local points: { any } = settings.server.antiEsp.aim[posture]
		table.insert(points, { up = 2, side = 0 })

		local passed: boolean, message: any = pcall(start)
		local at: string = `{debug.info(start, "s")}:{debug.info(start, "l") + 1}: server.antiEsp.aim.{posture} `

		table.remove(points)

		if passed then
			return false, `AntiEsp.start took 7 {posture} points`
		elseif string.find(tostring(message), at, 1, true) ~= 1 then
			return false, `AntiEsp.start's refusal read "{message}", where it names the line that called it, {at}`
		end
	end

	return true, nil
end
