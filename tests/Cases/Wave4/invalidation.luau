--[[
    An unavailable heightfield on a later ray cannot be hidden by an
    earlier clear hint or a blocker proof. A change during a query
    returns the pair to pending, without recording a hint.
--]]

--!strict
local Environment = require("../../Environment")
local Adaptive = require("../../Trials/Adaptive")
local roblox: any = require("@lune/roblox")

local BOXES: string = "src/Server/Boxes.luau"
local COUNT: number = 3

return function (): (boolean, string?)
	local trial = Adaptive.new(Environment.load(BOXES))
	local context: any =
		{ viewer = 1, viewerLife = 1, target = 2, targetLife = 1, revision = 0, aim = "Body", custom = false }
	local origins: { vector } = table.create(COUNT, vector.zero)
	local ends: { vector } = { vector.create(20, 1, 0), vector.create(20, 2, 0), vector.create(20, 3, 0) }
	local wall: any = roblox.Instance.new("Part")
	wall.Size = roblox.Vector3.new(1, 12, 12)
	wall.CFrame = roblox.CFrame.new(10, 0, 0)
	wall.Transparency = 0
	wall.Anchored = true
	wall.CanQuery = true
	wall.Parent = roblox.Instance.new("Folder")

	for _, failure: string in { "unavailable", "throws", "bad" } do
		for _, mode: string in { "proof", "hint" } do
			context.custom = false
			local clear = trial:test(mode, context, origins, ends, COUNT, function (_: vector, direction: vector)
				return direction.y ~= COUNT
			end)
			assert(clear)
			context.custom = true
			local function provider(_: vector, direction: vector, inspect: boolean): any
				if inspect then
					return wall
				elseif direction.y ~= 2 then
					return direction.y ~= COUNT
				elseif failure == "throws" then
					error("unavailable")
				elseif failure == "bad" then
					return "invalid"
				end
				return nil
			end

			local answer: boolean?, metrics = trial:test(mode, context, origins, ends, COUNT, provider)
			assert(answer == nil and metrics.unavailable and metrics.first == 1 and metrics.casts == 2)
			assert(metrics.proofs == 0)
		end
	end

	context.custom = false
	for _, key: string in { "revision", "viewerLife", "targetLife", "viewer", "target" } do
		local function change(): boolean
			context[key] += 1
			return false
		end
		local answer: boolean?, metrics = trial:test("hint", context, origins, ends, COUNT, change)
		assert(answer == nil and metrics.stale and metrics.clear == 0)
	end

	local valid: boolean = true
	context.current = function (): boolean
		return valid
	end
	local function edit(): any
		valid = false
		return wall
	end
	local answer: boolean?, metrics = trial:test("proof", context, origins, ends, COUNT, edit)
	assert(answer == nil and metrics.stale and metrics.casts == 1)
	local invalid: boolean?, stopped = trial:test("proof", context, origins, ends, COUNT, edit)
	assert(invalid == nil and stopped.stale and stopped.casts == 0)

	valid = true
	ends[2] = vector.create(20, 20, 0)
	local function moved(_: vector, _: vector, inspect: boolean): any
		if inspect then
			return wall
		end
		wall.CFrame = roblox.CFrame.new(40, 0, 0)
		return false
	end
	local stale: boolean?, changed = trial:test("proof", context, origins, ends, COUNT, moved)
	assert(stale == nil and changed.stale and changed.casts == 2)

	return true, nil
end
