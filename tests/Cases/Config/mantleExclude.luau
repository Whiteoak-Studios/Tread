--[[
    Both entry points take a list of mantle exclusions, empty or absent
    included, and the shared hash reads every root by its full name
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")

local CONFIG: string = "src/Config.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local PATH: string = "shared.step.mantleExclude"

type Refusal = { value: any, path: string }

return function (): (boolean, string | nil)
	local Config: any = Environment.load(CONFIG)
	local Example: any = Environment.load(EXAMPLE)
	local shared: any = Example.shared()
	local terrain: any = roblox.Instance.new("DataModel"):GetService("Workspace").Terrain
	local root: any = roblox.Instance.new("Folder")

	local refusals: { Refusal } = {
		{ value = root, path = PATH },
		{ value = { terrain, "Folder" }, path = `{PATH}[2]` },
		{ value = { [2] = root }, path = `{PATH}[2]` },
		{ value = { land = root }, path = `{PATH}.land` },
	}
	for _, trial: Refusal in refusals do
		shared.step.mantleExclude = trial.value
		local problem: string? = Example.refusal(Config.server, trial.path, shared, Example.server())
			or Example.refusal(Config.client, trial.path, shared, Example.client())
		if problem then
			return false, problem
		end
	end

	shared.step.mantleExclude = nil
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())
	local base: number = Config.hash(shared)

	shared.step.mantleExclude = {}
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())

	shared.step.mantleExclude = { terrain, root }
	Config.server(shared, Example.server())
	Config.client(shared, Example.client())
	local first: number = Config.hash(shared)
	if first == base then
		return false, "The hash ignored the mantle exclusion list"
	end

	shared.step.mantleExclude = { terrain, roblox.Instance.new("Folder") }
	if Config.hash(shared) ~= first then
		return false, "The same mantle roots by full name gave different hashes"
	end

	root.Name = "Hills"
	shared.step.mantleExclude = { terrain, root }
	if Config.hash(shared) == first then
		return false, "The hash ignored a renamed second mantle root"
	end

	return true, nil
end
