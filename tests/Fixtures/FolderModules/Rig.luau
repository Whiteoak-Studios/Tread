--[[
    The folder module loader cases' rig: the fixture folder module mapped
    by its file's path from before the split, bare or with its sibling, under
    a stand-in client module, a marker Random and a fallback that refuses
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Kit = require("../Exploits/Kit")

local SPLIT: string = "tests/Fixtures/FolderModules/Tools/Split.luau" -- No file now: the module is its folder

-- How a case mounts the folder module: bare, or with its sibling beside its init as Rojo syncs it
export type Options = { bare: boolean }

export type Rig = {
	split: any, -- The folder module's ModuleScript
	load: (target: any) -> any, -- Kit.loader over the rig's game
	network: { [string]: any }, -- The stand-in the dev scope's client module answers with
	random: { [string]: any }, -- What the loader's scope holds as Random
}

local Rig = {}

--[[
    An instance of a class, named and parented
--]]

local function create(className: string, name: string, parent: any): any
	local instance: any = roblox.Instance.new(className)
	instance.Name = name
	instance.Parent = parent

	return instance
end

--[[
    The fallback, which no require reaches while the rig mounts or stands
    in everything the folder module meets
--]]

local function refuse(target: any): any
	error(`{target:GetFullName()} went to the fallback, not the require the folder module runs in`)
end

--[[
    A fresh game with the folder module under ServerScriptService and the
    dev scope's client module stood in, a Kit.loader over it whose globals
    hold the marker Random. Nothing is required yet
--]]

function Rig.new(options: Options): Rig
	local dataModel: any = roblox.Instance.new("DataModel")
	local shared: any = create("Folder", "Shared", dataModel:GetService("ReplicatedStorage"))
	local client: any = create("ModuleScript", "Client", create("Folder", "Network", shared))
	local split: any = create("ModuleScript", "Split", dataModel:GetService("ServerScriptService"))

	if not options.bare then
		create("ModuleScript", "Sibling", split)
	end

	local network: { [string]: any } = {}
	local random: { [string]: any } = {}

	return {
		split = split,
		load = Kit.loader(dataModel, { [split] = SPLIT }, { [client] = network }, refuse, { Random = random }),
		network = network,
		random = random,
	}
end

return Rig
