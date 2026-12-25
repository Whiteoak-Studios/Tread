--[[
    The memory case's seeded scene: two sides alike of the same bodies,
    walls and fixed setups, verdict memory off on one and on on the other,
    the generator both draw from, and the lists of bodies changes pick from
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Environment = require("../../Environment")
local Twins = require("./Twins")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local SEED: number = 20261119 -- Park and Miller's generator's start, any whole number from 1 below its modulus
local SQUARE: number = 0 -- A fixed wall's turn about the vertical, square to the axes
local ON: boolean = true -- Verdict memory's switch
local OFF: boolean = false

-- Each body by its name and kind, where it starts, and whether it is a viewer
local BODIES: { { name: string, kind: string, at: vector, sees: boolean } } = {
	{ name = "North", kind = "Player", at = vector.create(0, 0, 0), sees = true },
	{ name = "East", kind = "Player", at = vector.create(40, 0, 10), sees = true },
	{ name = "West", kind = "Player", at = vector.create(-30, 0, -20), sees = true },
	{ name = "Runner", kind = "Player", at = vector.create(0, 0, -40), sees = false },
	{ name = "Lurker", kind = "Player", at = vector.create(20, 0, -35), sees = false },
	{ name = "Crawler", kind = "Player", at = vector.create(-25, 0, -50), sees = false },
	{ name = "Swimmer", kind = "Player", at = vector.create(10, 0, 30), sees = false },
	{ name = "Sleeper", kind = "Sleeper", at = vector.create(-10, 0, -60), sees = false },
	{ name = "Peeker", kind = "Player", at = vector.create(0, 0, 70), sees = false },
	{ name = "Strider", kind = "Player", at = vector.create(-40, 0, 60), sees = true },
	{ name = "Mark", kind = "Player", at = vector.create(-40, 0, 90), sees = false },
	{ name = "Croucher", kind = "Player", at = vector.create(-70, 0, 0), sees = false },
}

--[[
    Three fixed setups no other change walks, turns or moves. The pushed
    peeker shows past its wall only while an origin viewer's look-ahead is
    the clamp's top; the strider's leading ray clears its wall to the mark
    only while its velocity drifts it; the croucher shows its head over a
    low wall to the ghost's ground-level eye only while it stands, dry. So
    each look-ahead change, stride, posture and swim turns an answer
--]]

local FIXED: { [string]: boolean } = { Peeker = true, Strider = true, Mark = true, Croucher = true }
local PEEK: vector = vector.create(0, 0, 40)
local FIXED_WALLS: { { at: vector, size: vector } } = {
	{ at = vector.create(10, 5, 55), size = vector.create(40, 10, 1) },
	{ at = vector.create(-40, 5, 75), size = vector.create(20, 10, 1) },
	{ at = vector.create(-35, 1, 0), size = vector.create(1, 2, 8) },
}

--[[
    The walls the scene starts with: where each stands, its size and its
    turn about the vertical, in radians, the low ones topping out between a
    standing target's head and a crouched one's
--]]

local WALLS: { { at: vector, size: vector, turn: number } } = {
	{ at = vector.create(0, 2, -20), size = vector.create(40, 4, 1), turn = 0 },
	{ at = vector.create(15, 1.5, -28), size = vector.create(16, 3, 1), turn = 0.4 },
	{ at = vector.create(-20, 3, -35), size = vector.create(10, 8, 2), turn = -0.3 },
	{ at = vector.create(5, 1.75, 18), size = vector.create(24, 3.5, 1), turn = 0.1 },
	{ at = vector.create(25, 3, 0), size = vector.create(1, 8, 20), turn = 0 },
}

-- One harness and what it holds, built the same on both sides
export type Side = {
	harness: any,
	AntiEsp: any,
	folder: any,
	viewers: { any },
	slots: { [string]: number },
	walls: { any }, -- Each wall's part, in the order the scene's list holds them
}

-- The scene a case runs: its generator, its two sides, the slots its steps ask about and what its changes pick from
export type Scene = {
	roll: (count: number) -> number,
	plain: Side,
	remembering: Side,
	both: (change: (built: Side) -> ()) -> (),
	asked: { number }, -- Every body's slot in the order each run asks, the same on both sides
	targets: { string }, -- The movable bodies that are players and don't see
	walkers: { string }, -- Every movable body
	seeing: { string }, -- The movable viewers
	connected: { [string]: boolean }, -- Each viewer by its name, whether its connection reports a round trip
}

local MemoryScene = {}

--[[
    A Block part standing at a place in a folder, turned about the vertical
--]]

local function wallPart(folder: any, at: vector, size: vector, turn: number): any
	local part: any = roblox.Instance.new("Part")
	part.Size = roblox.Vector3.new(size.x, size.y, size.z)
	part.CFrame = roblox.CFrame.new(at.x, at.y, at.z) * roblox.CFrame.Angles(0, turn, 0)
	part.Parent = folder

	return part
end
MemoryScene.wallPart = wallPart

--[[
    The scene built afresh from its seed on a case's lying share, memory
    off on the plain side, which is built first, and on on the other
--]]

function MemoryScene.new(lyingShare: number): Scene
	local roll: (count: number) -> number = Twins.generator(SEED)

	--[[
	    One side with verdict memory on or off: the scene's walls in the
	    folder anti-ESP's occluders come from, its bodies, and the ghost
	--]]

	local function side(remember: boolean): Side
		local Harness: any = Environment.load(HARNESS)
		local harness: any = Harness.new(function (_: any, server: any)
			server.antiEsp.lyingShare = lyingShare

			-- At the top of the look-ahead's clamp, so a viewer losing its connection swings to the bottom
			server.bots.rtt = server.antiEsp.lookAheadMax
		end)
		Harness.AntiEsp.useMemory(remember)

		local folder: any = harness.server.antiEsp.include[1]
		harness.wall = Harness.parts(folder)

		local built: Side = {
			harness = harness,
			AntiEsp = Harness.AntiEsp,
			folder = folder,
			viewers = {},
			slots = {},
			walls = {},
		}

		for _, wall: { at: vector, size: vector, turn: number } in WALLS do
			table.insert(built.walls, wallPart(folder, wall.at, wall.size, wall.turn))
		end

		-- Kept out of the walls the scene's changes pick from, as the fixed bodies are kept out of its bodies
		for _, wall: { at: vector, size: vector } in FIXED_WALLS do
			wallPart(folder, wall.at, wall.size, SQUARE)
		end

		for _, body: { name: string, kind: string, at: vector, sees: boolean } in BODIES do
			local slot: number = harness:body(body.kind, body.at)
			built.slots[body.name] = slot

			if body.sees then
				table.insert(built.viewers, harness:viewer(body.name, slot))
			end
		end

		harness.states[built.slots.Peeker].velocity = PEEK

		table.insert(built.viewers, harness:viewer("Ghost", nil))

		return built
	end

	local plain: Side = side(OFF)
	local remembering: Side = side(ON)

	--[[
	    One change made the same on both sides, the plain side first
	--]]

	local function both(change: (built: Side) -> ())
		change(plain)
		change(remembering)
	end

	-- Every body's slot in the order each run asks, the same on both sides, and the movable ones
	local asked: { number } = {}
	local targets: { string } = {}
	local walkers: { string } = {}
	local seeing: { string } = {}
	for _, body: { name: string, kind: string, at: vector, sees: boolean } in BODIES do
		table.insert(asked, plain.slots[body.name])

		if FIXED[body.name] then
			continue
		end

		table.insert(walkers, body.name)

		if body.sees then
			table.insert(seeing, body.name)
		elseif body.kind == "Player" then
			table.insert(targets, body.name)
		end
	end

	local connected: { [string]: boolean } = {}
	for _, viewer: any in plain.viewers do
		connected[viewer.key.Name] = true
	end

	return {
		roll = roll,
		plain = plain,
		remembering = remembering,
		both = both,
		asked = asked,
		targets = targets,
		walkers = walkers,
		seeing = seeing,
		connected = connected,
	}
end

return MemoryScene
