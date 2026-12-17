--[[
    Loads one src/ or tests/Fixtures/ file for a case in a fresh fake game,
    mounted where dev.project.json puts it, beside Promise and a Volt that
    starts every runtime over the environment's own mock
--]]

--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes
local task = require("@lune/task")

local Volt = require("@volt")

local StandIns = require("./StandIns")

local SOURCE: string = "src" -- Mounted as ReplicatedStorage.Packages.Tread, where a game's install puts it
local PACKAGE: string = "Tread"
local FIXTURES: string = "tests/Fixtures" -- Mounted as ServerScriptService.Fixtures, as dev.project.json maps it
local FIXTURES_NAME: string = "Fixtures"
local INIT: string = "init.luau"
local MODULE_FILE: string = "^(.+)%.luau$" -- A file's name without its extension
local DEV_PACKAGES: string = "DevPackages" -- Where Wally installs Tread's dev dependencies, Promise among them
local PROMISE_LINK: string = `{DEV_PACKAGES}/Promise.lua`
local PROMISE_FILE: string = "lib/init.lua" -- Promise's module inside the folder Wally installs it in
local LINK: string = `_Index%["([^"]+)"%]%["([^"]+)"%]` -- The folder a Wally link file points its alias at
local SERVER: string = "server" -- A server schema's side
local PLAYER: string = "Player" -- The Name of the player a client runtime joins the mock as

type Module = {
	path: string, -- The file it runs, or what answers it in place of one
	loading: boolean,
	loaded: boolean,
	result: any,
}

type State = {
	modules: { [any]: Module }, -- Each ModuleScript this environment's require takes, by the instance
	paths: { [string]: any }, -- Each mounted file's ModuleScript, by its repo-relative path
	globals: { [string]: any },
	loaded: ((path: string) -> ())?,
}

-- What a case may add to an environment: globals every module in it sees in place of Lune's, such as a stand-in os,
-- and a function told each mounted file's path as the file finishes loading
export type Options = {
	globals: { [string]: any }?,
	loaded: ((path: string) -> ())?,
}

-- The overlap queries made of every environment's Workspace, and the latest one's part and params
type PartsInPart = {
	calls: number,
	part: any,
	params: any,
}

-- One Workspace's collision groups: each registered name, and each ordered pair set collidable or not
type CollisionGroups = {
	registered: { [string]: boolean },
	collidable: { [string]: boolean },
}

-- Each file's text, read once a run, since no file changes while the suite runs
local Sources: { [string]: string } = {}

-- Lune has no overlap query, so OverlapParams is a plain table of the filter the stand-in below is handed
local OverlapParams: { new: () -> { [string]: any } } = {
	new = function (): { [string]: any }
		return {}
	end,
}

local PartsInPart: PartsInPart = { calls = 0, part = nil, params = nil }

local Environment = {}

-- What a case reads to learn that code asked the engine's overlap query, and with what
Environment.partsInPart = PartsInPart

assert(fs.isFile(PROMISE_LINK), `{PROMISE_LINK} is missing; run wally install`)

local installed: string?, alias: string? = string.match(fs.readFile(PROMISE_LINK), LINK)
assert(installed and alias, `{PROMISE_LINK} names no installed folder; run wally install`)

local promiseSource: string = `{DEV_PACKAGES}/_Index/{installed}/{alias}/{PROMISE_FILE}`

-- Lune's Workspace has no GetPartsInPart, so each environment's finds no part, keeping the call for a case to read
roblox.implementMethod("Workspace", "GetPartsInPart", function (_: any, part: any, params: any): { any }
	PartsInPart.calls += 1
	PartsInPart.part = part
	PartsInPart.params = params

	return {}
end)

-- Each Workspace's collision groups, every one registered and the pairs set collidable or not, by the Workspace
local Groups: { [any]: CollisionGroups } = {}

-- A Workspace's collision groups, none registered the first time it is asked about
local function groupsOf(workspace: any): CollisionGroups
	local groups: CollisionGroups = Groups[workspace] or { registered = {}, collidable = {} }
	Groups[workspace] = groups

	return groups
end

-- Lune's Workspace has no collision groups, so each environment's keeps its own, which a case reads through the same
-- methods; a pair never set collides, and one naming a group never registered throws, as the engine's do
roblox.implementMethod("Workspace", "IsCollisionGroupRegistered", function (workspace: any, name: string): boolean
	return groupsOf(workspace).registered[name] == true
end)

roblox.implementMethod("Workspace", "RegisterCollisionGroup", function (workspace: any, name: string)
	groupsOf(workspace).registered[name] = true
end)

roblox.implementMethod(
	"Workspace",
	"CollisionGroupSetCollidable",
	function (workspace: any, a: string, b: string, on: boolean)
		local groups: CollisionGroups = groupsOf(workspace)
		if not (groups.registered[a] and groups.registered[b]) then
			error(`Collision group {a} or {b} is not registered`)
		end

		groups.collidable[`{a} {b}`] = on
		groups.collidable[`{b} {a}`] = on
	end
)

roblox.implementMethod(
	"Workspace",
	"CollisionGroupsAreCollidable",
	function (workspace: any, a: string, b: string): boolean
		return groupsOf(workspace).collidable[`{a} {b}`] ~= false
	end
)

--[[
    What a generated module's require of ReplicatedStorage.Packages.Volt
    gets: start runs its runtime over the environment's mock, as the server
    or as a player it joins, and mock is that mock, for a case to drive
--]]

local function voltStandIn(): { [string]: any }
	local mock: Volt.Mock = Volt.mock(task.spawn)

	return {
		mock = mock,

		start = function (schema: Volt.Schema): Volt.Runtime
			if schema.side == SERVER then
				return Volt.start(schema, mock.server)
			end

			local _, transport: Volt.Transport = mock:join(PLAYER)

			return Volt.start(schema, transport)
		end,
	}
end

--[[
    Names what a require was given, for the error that refuses it: an
    instance by its class and path, anything else by its type and value
--]]

local function describe(target: any): string
	if typeof(target) == "Instance" then
		return `the {target.ClassName} {target:GetFullName()}`
	end

	return `the {typeof(target)} {target}`
end

--[[
    Runs a ModuleScript's file once per environment with script set to it,
    as require does in Roblox, and errors naming anything else it is given
--]]

local function load(state: State, target: any): any
	local record: Module? = state.modules[target]
	if not record then
		error(`require could not resolve {describe(target)}, which no mounted file or override answers`, 3)
	elseif record.loaded then
		return record.result
	elseif record.loading then
		error(`{record.path} was required while it was still loading`, 3)
	end

	local scope: { [string]: any } = table.clone(state.globals)
	scope.script = target

	local chunk: (...any) -> ...any = luau.load(Sources[record.path], { debugName = record.path, environment = scope })

	record.loading = true
	local results: { n: number, [number]: any } = table.pack(pcall(chunk))
	record.loading = false

	if not results[1] then
		error(`{record.path} threw while loading: {results[2]}`, 0)
	elseif results.n ~= 2 then
		error(`{record.path} returned {results.n - 1} values, where a module returns exactly one`, 0)
	end

	record.loaded = true
	record.result = results[2]

	if state.loaded then
		state.loaded(record.path)
	end

	return results[2]
end

--[[
    Makes one Instance of the fake game's tree, named and parented where a
    mount or an override puts it
--]]

local function create(className: string, name: string, parent: any): any
	local instance: any = roblox.Instance.new(className)
	instance.Name = name
	instance.Parent = parent

	return instance
end

--[[
    Mounts one file as a ModuleScript, its text read once a run, and records
    it by its repo-relative path, where Environment.load looks it up
--]]

local function addFile(state: State, path: string, name: string, parent: any): any
	local module: any = create("ModuleScript", name, parent)

	if not Sources[path] then
		Sources[path] = fs.readFile(path)
	end

	state.modules[module] = { path = path, loading = false, loaded = false, result = nil }
	state.paths[path] = module

	return module
end

--[[
    Mounts a folder as Rojo maps it: a ModuleScript when it holds an
    init.luau, else a Folder, with each .luau file in it a ModuleScript and
    each folder in it mounted the same way
--]]

local function mount(state: State, directory: string, name: string, parent: any)
	local init: string = `{directory}/{INIT}`
	local instance: any

	if fs.isFile(init) then
		instance = addFile(state, init, name, parent)
	else
		instance = create("Folder", name, parent)
	end

	for _, entry: string in fs.readDir(directory) do
		local path: string = `{directory}/{entry}`
		local stem: string? = string.match(entry, MODULE_FILE)

		if fs.isDir(path) then
			mount(state, path, entry, instance)
		elseif stem and entry ~= INIT then
			addFile(state, path, stem, instance)
		end
	end
end

--[[
    The ModuleScript at a dotted path from a service, as GetFullName writes
    it, made with any folder on the way when nothing is mounted there
--]]

local function place(dataModel: any, path: string): any
	local segments: { string } = string.split(path, ".")
	assert(#segments > 1, `The override {path} names no module inside a service`)

	local current: any = dataModel:GetService(table.remove(segments, 1) :: string)
	local last: string = table.remove(segments) :: string

	for _, segment: string in segments do
		current = current:FindFirstChild(segment) or create("Folder", segment, current)
	end

	local found: any = current:FindFirstChild(last)
	if not found then
		return create("ModuleScript", last, current)
	end

	assert(found:IsA("ModuleScript"), `The override {path} names a {found.ClassName}, which require cannot take`)

	return found
end

--[[
    Loads one .luau file by its repo-relative path in a fresh environment
    and returns what it returns. Each override answers the require of the
    ModuleScript at its dotted path, such as ReplicatedStorage.Packages.Volt,
    with its value, in place of what is mounted there or where nothing is,
    and options add their globals and the function told of each load
--]]

function Environment.load(path: string, overrides: { [string]: any }?, options: Options?): any
	local dataModel: any = roblox.Instance.new("DataModel")
	local given: Options = options or {}
	local state: State = { modules = {}, paths = {}, globals = {}, loaded = given.loaded }

	state.globals = {
		game = dataModel,
		task = task,

		require = function (target: any): any
			return load(state, target)
		end,
	}

	-- The Roblox datatypes and Instance, which Lune's library holds under the names Roblox gives them
	for name: string, value: any in roblox do
		if string.match(name, "^%u") then
			state.globals[name] = value
		end
	end

	state.globals.OverlapParams = OverlapParams

	for name: string, value: any in given.globals or {} do
		state.globals[name] = value
	end

	StandIns.add(dataModel:GetService("RunService"))

	local packages: any = create("Folder", "Packages", dataModel:GetService("ReplicatedStorage"))

	if fs.isDir(SOURCE) then
		mount(state, SOURCE, PACKAGE, packages)
	end

	if fs.isDir(FIXTURES) then
		mount(state, FIXTURES, FIXTURES_NAME, dataModel:GetService("ServerScriptService"))
	end

	addFile(state, promiseSource, "Promise", packages)

	local volt: any = create("ModuleScript", "Volt", packages)
	state.modules[volt] = { path = "Volt's stand-in", loading = false, loaded = true, result = voltStandIn() }

	for target: string, value: any in overrides or {} do
		state.modules[place(dataModel, target)] =
			{ path = `the override at {target}`, loading = false, loaded = true, result = value }
	end

	-- A file split into a folder keeps its path, so a path no file holds answers with that folder's init.luau
	local stem: string? = string.match(path, MODULE_FILE)
	local module: any = state.paths[path] or stem and state.paths[`{stem}/{INIT}`]
	if not module then
		error(`{path} is no file this environment mounts; it loads the .luau files under {SOURCE} and {FIXTURES}`, 2)
	end

	return load(state, module)
end

return Environment
