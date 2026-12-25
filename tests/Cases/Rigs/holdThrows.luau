--[[
    A hold hook may fail after attaching a tool. Both the world rig and
    the copy must clear it before either can serve another slot.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local TEMPLATE: string = "tests/Fixtures/Rigs/Rig.luau"
local TOOL: string = "PartialTool"
local FIRST: number = 3
local OWNER: number = 4
local NEXT: number = 5

return function (): (boolean, string | nil)
	local Rigs: any = Environment.load(RIGS)
	local Rig: any = Environment.load(TEMPLATE)
	local settings: any = Rig.settings({})
	settings.pool = { spare = 1, recycleHidden = true }
	local failing: Model? = nil
	local refuseClear: boolean = false
	settings.hold = function (model: Model, held: any)
		if held then
			local tool: any = roblox.Instance.new("Folder")
			tool.Name = TOOL
			tool.Parent = model
			if model == failing then
				error("Fixture hold failed after attaching the tool")
			end
		elseif refuseClear then
			error("Fixture clear failed")
		else
			local tool: Instance? = model:FindFirstChild(TOOL)
			if tool then
				tool:Destroy()
			end
		end
	end

	local rigs: any = Rigs.new(settings, Rig.drawDistance, Rig.collision())
	local world: Model = rigs:checkout(FIRST, {})
	failing = world
	assert(not pcall(rigs.hold, rigs, FIRST, { item = 2 }), "The world rig's hook error was lost")
	assert(world:FindFirstChild(TOOL), "The hook never attached the tool")
	rigs:release(FIRST)
	assert(rigs:checkout(OWNER, {}, true) == world, "The next player did not reuse the world rig")
	assert(not world:FindFirstChild(TOOL), "The next player inherited a failed equip")

	local copy: Model = rigs._copy.rig
	failing = copy
	rigs:hold(OWNER, { item = 3 })
	assert(world:FindFirstChild(TOOL) and copy:FindFirstChild(TOOL), "The copy did not fail after attaching")
	rigs:release(OWNER)
	assert(not copy:FindFirstChild(TOOL) and not world:FindFirstChild(TOOL), "The copy or world rig kept its tool")

	-- A second error while stripping the tool must discard the damaged model
	failing = rigs:checkout(NEXT, {})
	assert(not pcall(rigs.hold, rigs, NEXT, { item = 4 }), "The final equip did not throw")
	refuseClear = true
	assert(not pcall(rigs.release, rigs, NEXT), "The clear error was lost")
	assert(not rigs._slots[NEXT] and rigs:checkout(NEXT, {}) ~= failing, "The damaged model went back into use")
	rigs:destroy()
	return true, nil
end
