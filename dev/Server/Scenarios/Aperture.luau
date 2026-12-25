--[[
    The live game's two stationary enemies look through two doors. A side
    window, visual leaf and moving wall separate the logical aperture from
    neighboring geometry. Observe both directed verdicts and relay sets.
--]]

--!strict
local HttpService = game:GetService("HttpService")
local Packages = game:GetService("ReplicatedStorage").Packages
local Server = game:GetService("ServerScriptService").Server
local Workspace = game:GetService("Workspace")

local Tread = require(Packages.Tread)
local Volt = require(Packages.Volt)

local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Engine = require(Packages.Tread.Step.Engine)
local Relay = require(Packages.Tread.Server.Relay)
local Tick = require(Packages.Tread.Server.Tick)

local Anchored = require(Server.Functions.Anchored)
local Aperture = require(Server.Aperture)
local CityOccluders = require(Server.Functions.CityOccluders)
local Game = require(Server.Game)
local WaitFor = require(Server.Functions.WaitFor)
local Wiring = require(Server.Config.Wiring)

local TOP: number = Wiring.top
local SPAN: number = 10 -- The sight line runs from -10 to +10 studs along X
local PROXY: Vector3 = Vector3.new(0.2, 6, 4)
local WALL: Vector3 = Vector3.new(0.1, 6, 6)

type Bounds = Tread.OcclusionBounds
type Made = {
	stage: Folder,
	roots: Folder,
	bots: { Volt.Bot },
	characters: { Tread.Character },
}

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, TOP + y, z)
end

local function bounds(part: BasePart): Bounds
	return { cframe = part.CFrame, size = part.Size }
end

local function build(handle: Tread.Server, made: Made, name: string, x: number): Tread.Character
	local bot: Volt.Bot = Volt.addBot(name)
	table.insert(made.bots, bot)
	local character: Tread.Character = handle:create(bot, at(x, Wiring.lift, 0))
	table.insert(made.characters, character)
	return character
end

local function slotOf(character: any): number
	return character._slot
end

-- Check only after a fresh tick has run. The reference hold allows a delay on loss of sight
local function expect(label: string, west: Tread.Character, east: Tread.Character, forward: boolean, reverse: boolean)
	local edit: number = Tick.counts()
	local a: number = slotOf(west)
	local b: number = slotOf(east)
	local reached: boolean = WaitFor(Wiring.seconds, function (): boolean
		return Tick.counts() > edit
			and AntiEsp.reason(west.player, b) == (if forward then "Clear" else "Hidden")
			and AntiEsp.reason(east.player, a) == (if reverse then "Clear" else "Hidden")
			and Relay.isSent(west.player, b) == forward
			and Relay.isSent(east.player, a) == reverse
	end)

	local row: string = HttpService:JSONEncode({
		edit = label,
		tick = edit,
		observed = Tick.counts(),
		westToEast = AntiEsp.reason(west.player, b),
		eastToWest = AntiEsp.reason(east.player, a),
		eastSent = Relay.isSent(west.player, b),
		westSent = Relay.isSent(east.player, a),
	})
	print(`Aperture {row}`)
	assert(reached, row)
end

local function drive(handle: Tread.Server, made: Made)
	local floor: Vector3 = Wiring.floor
	Anchored("Floor", floor, at(0, -floor.Y / 2, 0), true, true, made.stage)
	local function proxy(name: string, size: Vector3, frame: CFrame): Part
		return Anchored(name, size, frame, false, true, made.roots)
	end

	local function site(name: string, x: number): Aperture.Site
		local part: Part = Anchored(name, PROXY, at(x, 3, 0), false, false, made.roots)
		return Aperture.new(handle, bounds(part), function (blocked: boolean)
			part.CanQuery = blocked
		end)
	end

	local westFrame: Part = proxy("Frame", Vector3.new(0.2, 6, 2), at(0, 3, -3))
	local jamb: Part = proxy("Jamb", Vector3.new(0.2, 6, 1), at(0, 3, 2.5))
	local sill: Part = proxy("Sill", Vector3.new(0.2, 3, 2), at(0, 1.5, 4))
	local lintel: Part = proxy("Lintel", Vector3.new(0.2, 1, 2), at(0, 5.5, 4))
	local edge: Part = proxy("Edge", Vector3.new(0.2, 6, 1), at(0, 3, 5.5))
	handle:occlusionChanged(nil, { cframe = at(0, 3, 1), size = Vector3.new(0.2, 6, 10) })

	-- This leaf remains queryable outside the anti-ESP roots even after the server accepts open
	local leaf: Part = Anchored("Leaf", PROXY, at(0, 3, 0), false, true, made.stage)
	local ray = Engine.occluder({ made.roots })
	local function window()
		local function hit(y: number, z: number): Instance?
			return ray(vector.create(-SPAN, TOP + y, z), vector.create(2 * SPAN, 0, 0))
		end

		assert(hit(4, -3) == westFrame and hit(4, 2.5) == jamb and hit(4, 5.5) == edge, "Frame changed")
		assert(hit(2, 4) == sill and hit(5.5, 4) == lintel and hit(4, 4) == nil, "Window changed")
	end

	local first: Aperture.Site = site("DoorA", 0)
	local second: Aperture.Site = site("DoorB", 4)
	local door: Aperture.Door = assert(Aperture.place(first), "Failed first placement")
	local other: Aperture.Door = assert(Aperture.place(second), "Failed second placement")
	local west: Tread.Character = build(handle, made, "ApertureWest", -SPAN)
	local east: Tread.Character = build(handle, made, "ApertureEast", SPAN)
	expect("closed", west, east, false, false)
	local occupied: Aperture.Site = site("Occupied", -SPAN)
	assert(not Aperture.place(occupied), "Placed across a live hull")
	assert(not Aperture.open(door, 1, false) and first.revision == 1, "Denied open changed cover")
	expect("denied", west, east, false, false)
	assert(Aperture.open(door, 2, true) and not Aperture.open(door, 2, true), "Duplicate open")
	expect("second door", west, east, false, false)
	window()
	assert(Aperture.open(other, 1, true), "Second door denied")
	expect("leaf still closed", west, east, true, true)
	window()
	leaf.CFrame = at(0, 3, -5)

	local stale: Aperture.Token = assert(Aperture.close(door, 3, true), "Initial close denied")
	expect("closing", west, east, true, true)
	assert(Aperture.open(door, 4, true), "Reopen denied")
	local latest: Aperture.Token = assert(Aperture.close(door, 5, true), "Replacement close denied")
	assert(not Aperture.fullyClosed(door, stale) and first.revision == 2, "Stale completion changed cover")
	expect("stale completion", west, east, true, true)
	leaf.CFrame = at(0, 3, 0)
	assert(Aperture.fullyClosed(door, latest), "Latest close rejected")
	expect("fully closed", west, east, false, false)
	assert(Aperture.remove(door), "Removal denied")
	expect("removed", west, east, true, true)
	local replacement: Aperture.Door = assert(Aperture.place(first), "Replacement failed")
	assert(
		replacement.generation ~= door.generation and not Aperture.fullyClosed(replacement, latest),
		"Old completion closed replacement"
	)
	expect("rebuilt", west, east, false, false)
	assert(Aperture.open(replacement, 1, true), "Replacement did not open")
	expect("reopened", west, east, true, true)

	-- The near end of the sight-check fixture's wall is four studs from the west bot
	local wall: Part = proxy("Wall", WALL, at(-6, 3, 0))
	handle:occlusionChanged(nil, bounds(wall))
	expect("wall placed", west, east, false, false)
	local before: Bounds = bounds(wall)
	wall.Size = Vector3.new(0.1, 4.5, 6)
	wall.CFrame = at(-6, 2.25, 0)
	handle:occlusionChanged(before, bounds(wall))
	expect("low wall", west, east, false, true)
	before = bounds(wall)
	wall.CFrame = at(-6, 2.25, 12)
	handle:occlusionChanged(before, bounds(wall))
	expect("moved aside", west, east, true, true)
	before = bounds(wall)
	wall.Size = WALL
	wall.CFrame = at(-6, 3, 0)
	handle:occlusionChanged(before, bounds(wall))
	expect("returned", west, east, false, false)
	wall.CanQuery = false
	handle:occlusionChanged(bounds(wall), bounds(wall))
	expect("transparent", west, east, true, true)
	window()
end

-- Keep all temporary objects and bot lifetimes local to this run, including on a failing assertion
return function (): (boolean, string | nil)
	local handle: Tread.Server = Game.get()
	local roots: Instance = assert(CityOccluders(), "No city occluders")
	local content: Instance = assert(Workspace:FindFirstChild("TestContent"), "No test content")
	local made: Made = { stage = Instance.new("Folder"), roots = Instance.new("Folder"), bots = {}, characters = {} }
	made.stage.Name = "ApertureStage"
	made.roots.Name = "ApertureProxies"
	made.stage.Parent = content
	made.roots.Parent = roots

	local passed: boolean, problem: any = pcall(drive, handle, made)
	for _, character: Tread.Character in made.characters do
		character:destroy()
	end
	for _, bot: Volt.Bot in made.bots do
		Volt.removeBot(bot)
	end
	made.stage:Destroy()
	made.roots:Destroy()
	handle:occlusionChanged(nil, nil)
	if not passed then
		return false, tostring(problem)
	end

	return true, nil
end
