--[[
    A pool given rigFolder draws its rigs there and makes no TreadRigs, and
    destroying it leaves the folder, while a pool given none makes TreadRigs
    in the Workspace and destroys it with itself
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out Instance, implementProperty and implementMethod

local Environment = require("../../Environment")

local RIGS: string = "src/Client/Rigs/init.luau"
local RIG: string = "tests/Fixtures/Rigs/Rig.luau"
local STATE: string = "src/Step/State.luau"
local ANIMATE: string = "ReplicatedStorage.Packages.Tread.Client.Rigs.Animate" -- Where the pool requires it
local MADE: string = "TreadRigs" -- The folder a pool given none makes

local SLOT: number = 2
local DISTANCE: number = 10

return function (): (boolean, string | nil)
	-- Lune's RunService has no PreSimulation and its Workspace no BulkMoveTo, which a drawn rig needs. Lune takes one
	-- registration of each a run, so a case that ran first may have made it
	pcall(roblox.implementProperty, "RunService", "PreSimulation", function (_: any): any
		return {
			Connect = function (_: any, _: () -> ()): any
				return { Disconnect = function (_: any) end }
			end,
		}
	end)
	pcall(roblox.implementMethod, "Workspace", "BulkMoveTo", function (_: any, parts: { any }, cframes: { any }, _: any)
		for index: number, part: any in parts do
			part.CFrame = cframes[index]
		end
	end)

	-- Lune loads no animation, so Animate's stand-in plays nothing
	local function nothing() end
	local Animate: { [string]: any } = {
		check = nothing,
		places = function (_: any, _: any): { any }
			return {}
		end,
		load = function (rig: Model, _: any, _: any, _: any, _: any): any
			return { rig = rig, tracks = {} }
		end,
		detail = nothing,
		pose = nothing,
		aim = nothing,
		plant = nothing,
		layer = nothing,
		stop = nothing,
		watch = nothing,
		markers = function (_: any): { string }
			return {}
		end,
		release = nothing,
	}

	-- The pool's game is one the case holds, so the folder it gives sits in the pool's own Workspace
	local dataModel: any = roblox.Instance.new("DataModel")
	local space: any = dataModel:GetService("Workspace")

	local Rigs = Environment.load(RIGS, { [ANIMATE] = Animate }, { globals = { game = dataModel } })
	local Rig = Environment.load(RIG)
	local State = Environment.load(STATE)

	local state = State.new()
	state.mode = "Ground"

	-- 1) A folder given, deep in the Workspace, holds the drawn rig, and outlives the pool
	local holder: any = roblox.Instance.new("Model")
	holder.Parent = space
	local folder: any = roblox.Instance.new("Folder")
	folder.Name = "Characters"
	folder.Parent = holder

	local settings: any = Rig.settings({})
	settings.rigFolder = folder
	local rigs = Rigs.new(settings, Rig.drawDistance, Rig.collision())
	local rig: any = rigs:checkout(SLOT, {})
	rigs:pose(SLOT, state, DISTANCE, 0)

	if rig.Parent ~= folder then
		return false, `A pool given rigFolder drew its rig in {rig.Parent and rig.Parent:GetFullName()}`
	elseif space:FindFirstChild(MADE) then
		return false, `A pool given rigFolder made {MADE} as well`
	end

	rigs:destroy()
	if folder.Parent ~= holder then
		return false, "Destroying a pool took away the rigFolder it was given"
	elseif #folder:GetChildren() ~= 0 then
		return false, `Destroying a pool left {#folder:GetChildren()} of its own instances in the rigFolder`
	end

	-- 2) The Workspace itself serves as the folder
	local bareSettings: any = Rig.settings({})
	bareSettings.rigFolder = space
	local bare = Rigs.new(bareSettings, Rig.drawDistance, Rig.collision())
	local bareRig: any = bare:checkout(SLOT, {})
	bare:pose(SLOT, state, DISTANCE, 0)
	if bareRig.Parent ~= space then
		return false, "A pool given the Workspace as rigFolder drew its rig elsewhere"
	end

	bare:destroy()
	if space.Parent ~= dataModel then
		return false, "Destroying a pool given the Workspace as rigFolder took the Workspace away"
	end

	-- 3) With none, the pool makes its own folder in the Workspace, and destroying it takes the folder away
	local own = Rigs.new(Rig.settings({}), Rig.drawDistance, Rig.collision())
	local ownRig: any = own:checkout(SLOT, {})
	own:pose(SLOT, state, DISTANCE, 0)

	local made: any = space:FindFirstChild(MADE)
	if made == nil or ownRig.Parent ~= made then
		return false, `A pool given no rigFolder drew its rig outside a {MADE} of its own`
	end

	own:destroy()
	if space:FindFirstChild(MADE) then
		return false, `Destroying a pool given no rigFolder left its {MADE}`
	end

	return true, nil
end
