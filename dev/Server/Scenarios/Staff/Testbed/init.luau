--[[
    What each staff scenario builds on: a floor of its own under the test
    content, its bots and the inputs that drive them, its run from floor to
    clean-up, and the waits and teleports merged on from the file beside it
--]]

--!strict
local Testbed = {}
Testbed.__index = Testbed

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Game = require(ServerScriptService.Server.Game)
local Programs = require(ServerScriptService.Server.Bots.Programs)
local Types = require(script.Parent.Config.Types.Testbed)
local Waits = require(script.Waits)

local FLOOR: Vector3 = require(ServerScriptService.Server.Config.Staff).floor.size
local LIFT: number = require(ServerScriptService.Server.Config.Staff).floor.lift
local SEED: number = 1 -- A driven bot has no faults, so nothing its generator draws ever matters
local SEPARATOR: string = "; " -- Between the parts of a report

type Fields = Types.Fields
type Inputs = Types.Inputs
type Self = Types.Testbed

--[[
    Lays a scenario's floor, its top at the center given, in a folder named
    for the scenario under Workspace.TestContent, whose parts the dev game's
    casts include. It errors when the place has no test content or another
    run's bots are still on the server, since the clean-up removes every bot
--]]

function Testbed.new(name: string, center: Vector3): Self
	local server: Tread.Server, shared: Tread.Shared = Game.get()

	Fleet.start()
	if #Fleet.entries() > 0 then
		error(`another run's {#Fleet.entries()} bots are still on the server`, 2)
	end

	local testContent: Instance? = Workspace:FindFirstChild("TestContent")
	if not testContent then
		error("Workspace.TestContent is missing, so the dev game's casts include nothing this could build in", 2)
	end

	local folder: Folder = Instance.new("Folder")
	folder.Name = name

	local fields: Fields = {
		_server = server,
		_rates = shared.rates,
		_name = name,
		_center = center,
		_folder = folder,
		_targets = #server:getAll(),
		_teardowns = {} :: { () -> () },
		_ended = {} :: { [Tread.Character]: boolean },
	}
	local self: Self = setmetatable(fields, Testbed) :: any
	local collides: boolean = true -- The bodies stand on the floor

	self:part("Floor", FLOOR, CFrame.new(center - Vector3.new(0, FLOOR.Y / 2, 0)), collides)
	folder.Parent = testContent

	return self
end

--[[
    A staff scenario's whole run: its floor laid, its checks run on the
    testbed with the problems and figures they add to, everything it made
    taken away whatever they found, and its figures printed under its name.
    Gives whether nothing failed, with the figures, or what failed
--]]

function Testbed.run(
	name: string,
	center: Vector3,
	checks: (testbed: Self, problems: { string }, figures: { string }) -> ()
): (boolean, string | nil)
	local built: boolean, made: any = pcall(Testbed.new, name, center)
	if not built then
		return false, `its floor could not be laid: {made}`
	end

	local testbed: Self = made
	local problems: { string } = {}
	local figures: { string } = {}

	local ran: boolean, failure: any = pcall(checks, testbed, problems, figures)
	if not ran then
		table.insert(problems, `the checks threw: {failure}`)
	end

	-- Everything it made goes, whatever the checks found
	for _, problem: string in testbed:clean() do
		table.insert(problems, problem)
	end

	local line: string = table.concat(figures, SEPARATOR)
	print(`{name}: {line}`)

	if #problems > 0 then
		return false, table.concat(problems, SEPARATOR)
	end

	return true, line
end

--[[
    An anchored part in the scenario's folder that touches nothing, which
    the bodies' casts meet when it collides
--]]

function Testbed.part(self: Self, name: string, size: Vector3, cframe: CFrame, canCollide: boolean): Part
	local queried: boolean = true -- Every part a scenario builds is one the bodies' casts may meet

	return Anchored(name, size, cframe, canCollide, queried, self._folder)
end

--[[
    Where a body is built or sent: the floor's center moved by an offset,
    lifted so the body settles onto what lies under it, and facing along a
    yaw of the step's
--]]

function Testbed.place(self: Self, offset: Vector3, yaw: number): CFrame
	return CFrame.new(self._center + offset + Vector3.new(0, LIFT, 0)) * CFrame.Angles(0, yaw, 0)
end

-- A program that sends whatever its inputs hold on each tick
local function drive(inputs: Inputs): Programs.Steer
	return function (command: Tread.Command, _: number, _: vector)
		command.forward = inputs.forward
		command.right = inputs.right
		command.yaw = inputs.yaw
		command.sprint = inputs.sprint
		command.crouch = inputs.crouch
		command.jump = inputs.jump or false
	end
end

--[[
    A bot of the harness, which sends a Move every relay tick, driven by
    its inputs or standing at rest with none, and its character built at a
    CFrame. The clean-up removes it with every other bot
--]]

function Testbed.bot(self: Self, name: string, at: CFrame, inputs: Inputs?): Tread.Character
	local steer: Programs.Steer = Programs.idle()
	if inputs then
		steer = drive(inputs)
	end

	local entry: Fleet.Entry = Fleet.add({
		name = `{self._name}{name}`,
		group = self._name,
		at = at,
		steer = steer,
		faults = nil,
		seed = SEED,
	})

	return entry.character
end

-- One of Volt's bots with no client side and no character, which the clean-up removes
function Testbed.bare(self: Self, name: string): Volt.Bot
	local bot: Volt.Bot = Volt.addBot(`{self._name}{name}`)
	self:own(function ()
		Volt.removeBot(bot)
	end)

	return bot
end

--[[
    A bare bot's character built at a CFrame, which sends no Move and so
    stands in for every tick. The clean-up destroys it unless the run
    destroyed it itself through testbed:delete
--]]

function Testbed.plain(self: Self, name: string, at: CFrame): Tread.Character
	local bot: Volt.Bot = self:bare(name)
	local character: Tread.Character = self._server:create(bot, at)

	self:own(function ()
		if not self._ended[character] then
			character:destroy()
		end
	end)

	return character
end

-- Destroys a character the run made, which the clean-up then leaves alone
function Testbed.delete(self: Self, character: Tread.Character)
	self._ended[character] = true
	character:destroy()
end

-- Something the clean-up runs, newest first: a disconnect, a removal or a restore
function Testbed.own(self: Self, teardown: () -> ())
	table.insert(self._teardowns, teardown)
end

--[[
    The first real player who has a character, and that character, nil for
    none: an NPC has no player, and a bot's is no Instance
--]]

function Testbed.real(self: Self): (Player?, Tread.Character?)
	for _, target: Tread.Target in self._server:getAll() do
		local owner: any = (target :: any).player
		if typeof(owner) == "Instance" then
			return owner :: Player, target :: Tread.Character
		end
	end

	return nil, nil
end

--[[
    Takes away everything the run made, whatever its checks found: each
    teardown it owns, newest first, then every bot, then its folder, and
    checks the handle lists the same targets it did before. Gives what
    failed, empty when nothing did
--]]

function Testbed.clean(self: Self): { string }
	local problems: { string } = {}
	local teardowns: { () -> () } = self._teardowns

	for index: number = #teardowns, 1, -1 do
		local ran: boolean, failure: any = pcall(teardowns[index])
		if not ran then
			table.insert(problems, `taking away what it made threw: {failure}`)
		end
	end

	table.clear(teardowns)

	for _, problem: string in Fleet.clear() do
		table.insert(problems, problem)
	end

	self._folder:Destroy()

	local left: number = #self._server:getAll()
	if left ~= self._targets then
		table.insert(problems, `after the clean-up getAll gave {left} targets, where it gave {self._targets} before`)
	end

	return problems
end

local _: Types.Own, _: Types.Waits = Testbed, Waits
local _: typeof(Waits) = {} :: Types.Waits

-- The waits and the teleport are defined in the file beside this one, and a name defined twice is a bug
local parts: { any } = { Waits }

for _, part in parts do
	for name: string, method in part do
		assert(Testbed[name] == nil, `Testbed.{name} is defined twice`)
		Testbed[name] = method
	end
end

return Testbed
