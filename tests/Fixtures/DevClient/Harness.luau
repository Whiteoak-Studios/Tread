--[[
    Loads the dev game's client modules for a case as the dev place runs
    them, each in one fresh fake game with Tread mounted, whose require also
    hands the case Tread's own modules and the fixtures
--]]

--!strict
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local Environment = require("../../Environment")
local Kit = require("../Exploits/Kit")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local CONFIG: string = "Config" -- The config module a dev module's folder holds, which it requires beside it
local FILE_NAME: string = "[^/]+$" -- A path's file name, which its folder's config file takes the place of

export type Game = {
	game: any, -- The fake game
	load: (path: string) -> any, -- What a dev module at a repo-relative path returns, run afresh in this game
	tread: (path: string) -> any, -- A module of Tread's, by its dotted path inside the package
	fixture: (path: string) -> any, -- A fixture, by its dotted path inside tests/Fixtures
}

local Harness = {}

--[[
    A fresh fake game, under the same game, require and datatypes Tread's
    own modules get there, which loads dev modules and hands out Tread's
    modules and the fixtures by their place in it
--]]

function Harness.new(): Game
	local globals: any = Environment.load(GLOBALS)
	local dataModel: any = globals.game

	--[[
	    The instance at a dotted path below a folder, as the game's require
	    takes it
	--]]

	local function find(root: any, path: string): any
		local instance: any = root
		for _, segment: string in string.split(path, ".") do
			instance = instance:FindFirstChild(segment)
		end

		return instance
	end

	return {
		game = dataModel,

		-- Each load runs the file as a ModuleScript of its own, which a folder module's files are synced under, beside
		-- its folder's Config when the folder holds one, as the dev place mounts them
		load = function (path: string): any
			local module: any = roblox.Instance.new("ModuleScript")
			local files: { [any]: string } = { [module] = path }
			local config: string = (string.gsub(path, FILE_NAME, `{CONFIG}.luau`))

			if config ~= path and fs.isFile(config) then
				local folder: any = roblox.Instance.new("Folder")
				local sibling: any = roblox.Instance.new("ModuleScript")
				sibling.Name = CONFIG
				sibling.Parent = folder
				module.Parent = folder
				files[sibling] = config
			end

			return Kit.loader(dataModel, files, {}, globals.require)(module)
		end,

		tread = function (path: string): any
			local package: any = dataModel:GetService("ReplicatedStorage").Packages.Tread

			return globals.require(find(package, path))
		end,

		fixture = function (path: string): any
			return globals.require(find(dataModel:GetService("ServerScriptService").Fixtures, path))
		end,
	}
end

return Harness
