--[[
    The test content the doorway and window check reads and lays: the
    marker parts under its configured folders, and each bot's platform
--]]

--!strict
--!native
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Anchored = require(ServerScriptService.Server.Functions.Anchored)

local OpeningsConfig = require(ServerScriptService.Server.Config.Reveals).openings

local FOLDERS: { { string } } = OpeningsConfig.folders
local PLATFORM: Vector3 = OpeningsConfig.platform

local Content = {}

-- Every marker part under the configured folders, by full name, and the folders that are missing
function Content.markers(): ({ BasePart }, { string })
	local found: { BasePart } = {}
	local missing: { string } = {}

	for _, path: { string } in FOLDERS do
		local current: Instance? = Workspace
		for _, name: string in path do
			current = current and current:FindFirstChild(name)
		end

		if not current then
			table.insert(missing, `Workspace.{table.concat(path, ".")}`)
			continue
		end

		for _, descendant: Instance in current:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(found, descendant)
			end
		end
	end

	table.sort(found, function (a: BasePart, b: BasePart): boolean
		return a:GetFullName() < b:GetFullName()
	end)

	return found, missing
end

-- A platform a bot stands on, its top at the feet given
function Content.platform(feet: Vector3, parent: Instance)
	local canCollide: boolean = true -- The bot stands on it
	local canQuery: boolean = true -- The step's casts meet it, as they meet any floor
	Anchored("Platform", PLATFORM, CFrame.new(feet - Vector3.new(0, PLATFORM.Y / 2, 0)), canCollide, canQuery, parent)
end

return Content
