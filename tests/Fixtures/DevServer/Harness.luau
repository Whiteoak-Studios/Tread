--[[
    A fresh fake game for a case with the dev game's server side mounted as
    dev.project.json mounts it, dev/Server, dev/Shared and the dev scope's
    generated modules beside Tread, and a require that runs them in place
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")
local Kit = require("../Exploits/Kit")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"

-- Where dev.project.json mounts each folder of the dev game's server side: a service, then the path inside it
type Mount = { directory: string, service: string, path: { string } }

local MOUNTS: { Mount } = {
	{ directory = "dev/Server", service = "ServerScriptService", path = { "Server" } },
	{ directory = "dev/Network", service = "ReplicatedStorage", path = { "Shared", "Network" } },
	{ directory = "dev/Shared", service = "ReplicatedStorage", path = { "Shared", "Dev" } },
}

export type Loaded = {
	game: any, -- The fake game
	require: (target: any) -> any, -- Requires a dev module by its instance, or anything Tread's environment mounts
	mock: any, -- The Volt mock the dev scope's runtimes run over
}

local Harness = {}

--[[
    The folder at a path inside a service, made with each folder on the way
--]]

local function folderAt(dataModel: any, service: string, path: { string }): any
	local current: any = dataModel:GetService(service)

	for _, name: string in path do
		local found: any = current:FindFirstChild(name)
		if not found then
			found = roblox.Instance.new("Folder")
			found.Name = name
			found.Parent = current
		end

		current = found
	end

	return current
end

--[[
    Builds the fake game: Tread's environment, with the dev game's modules
    mounted where the place has them as Rojo syncs them, a folder holding an
    init.luau one module. Its require runs a dev module once, with script
    set to it and the Roblox datatypes in scope, and hands any other
    instance to Tread's environment
--]]

function Harness.load(): Loaded
	local globals: any = Environment.load(GLOBALS)
	local dataModel: any = globals.game
	local files: { [any]: string } = {} -- Each mounted module's file

	for _, entry: Mount in MOUNTS do
		Kit.sync(folderAt(dataModel, entry.service, entry.path), entry.directory, files)
	end

	local packages: any = dataModel:GetService("ReplicatedStorage").Packages

	return {
		game = dataModel,
		require = Kit.loader(dataModel, files, {}, globals.require),
		mock = globals.require(packages.Volt).mock,
	}
end

return Harness
