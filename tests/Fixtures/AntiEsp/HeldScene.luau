--[[
    The held case's scene: two sides alike of the same bodies and teams over
    one wall, and each change a game, the server and the slot table make
    inside a hold, in an order where order matters
--]]

--!strict
local Twins = require("./Twins")

local RED: number = 1
local BLUE: number = 2
local FRESH_AT: vector = vector.create(-30, 0, -10) -- Where the body made inside the hold stands

-- Each body by its name and kind, where it starts, and whether it is a viewer
local BODIES: { Twins.Body } = {
	{ name = "First", kind = "Player", at = vector.create(0, 0, 0), sees = true },
	{ name = "Second", kind = "Player", at = vector.create(40, 0, 0), sees = true },
	{ name = "Mate", kind = "Player", at = vector.create(0, 0, -30), sees = false },
	{ name = "Enemy", kind = "Player", at = vector.create(-50, 0, -60), sees = false },
	{ name = "Napper", kind = "Player", at = vector.create(20, 0, -40), sees = false },
	{ name = "Changing", kind = "Player", at = vector.create(60, 0, -20), sees = false },
	{ name = "Reborn", kind = "Player", at = vector.create(-10, 0, 70), sees = false },
	{ name = "Doomed", kind = "Player", at = vector.create(0, 0, -300), sees = false },
	{ name = "Sleeper", kind = "Sleeper", at = vector.create(-20, 0, -40), sees = false },
	{ name = "Guard", kind = "Npc", at = vector.create(20, 0, -20), sees = false },
}

type Side = Twins.Side

-- One change made inside the hold, by the name a case gives when it changed something
export type Change = {
	name: string,
	run: (built: Side) -> (),
}

-- The scene a case runs: its wall, the side that holds and its plain twin, the slots asked about and the changes
export type Scene = {
	walls: Twins.Walls,
	held: Side,
	plain: Side,
	asked: { number }, -- Every body's slot, the same on both sides
	changes: { Change },
}

local HeldScene = {}

HeldScene.red = RED
HeldScene.blue = BLUE

--[[
    One side of the scene, its teams given once its viewers are made
--]]

local function side(walls: Twins.Walls, lyingShare: number): Side
	local built: Side = Twins.side(BODIES, walls, lyingShare)
	built.AntiEsp.setTeam(built.slots.First, RED)
	built.AntiEsp.setTeam(built.slots.Mate, RED)
	built.AntiEsp.setTeam(built.slots.Second, BLUE)

	return built
end

--[[
    The scene built afresh on a case's lying share, the side that holds
    made before its plain twin
--]]

function HeldScene.new(lyingShare: number): Scene
	local walls: Twins.Walls = Twins.walls()
	local held: Side = side(walls, lyingShare)
	local plain: Side = side(walls, lyingShare)

	-- Every body's slot, the same on both sides
	local asked: { number } = {}
	for _, body: Twins.Body in BODIES do
		table.insert(asked, held.slots[body.name])
	end

	-- Every change a game, the server and the slot table make, in an order where order matters
	local changes: { Change } = {
		{
			name = "the enemy's team twice",
			run = function (built: Side)
				built.AntiEsp.setTeam(built.slots.Enemy, RED)
				built.AntiEsp.setTeam(built.slots.Enemy, BLUE)
			end,
		},
		{
			name = "the teammate's team taken away",
			run = function (built: Side)
				built.AntiEsp.setTeam(built.slots.Mate, nil)
			end,
		},
		{
			name = "a team given before a new life",
			run = function (built: Side)
				built.AntiEsp.setTeam(built.slots.Changing, RED)
				built.harness:reborn(built.slots.Changing)
			end,
		},
		{
			name = "a team given after a new life",
			run = function (built: Side)
				built.harness:reborn(built.slots.Reborn)
				built.AntiEsp.setTeam(built.slots.Reborn, RED)
			end,
		},
		{
			name = "a viewer's own body taking a new life",
			run = function (built: Side)
				built.harness:reborn(built.slots.First)
			end,
		},
		{
			name = "a player falling asleep",
			run = function (built: Side)
				built.Slots.setEntry(built.slots.Napper, { kind = "Sleeper", rig = "A" })
			end,
		},
		{
			name = "a viewer's own body moved",
			run = function (built: Side)
				built.AntiEsp.moved(built.slots.Second)
			end,
		},
		{
			name = "a body released",
			run = function (built: Side)
				built.Slots.release(built.slots.Doomed)
				built.harness.states[built.slots.Doomed] = nil
			end,
		},
		{
			name = "a body made",
			run = function (built: Side)
				built.fresh = built.harness:body("Player", FRESH_AT)
			end,
		},
		{
			name = "a viewer leaving",
			run = function (built: Side)
				built.AntiEsp.leave(built.viewers[2].key)
			end,
		},
	}

	return {
		walls = walls,
		held = held,
		plain = plain,
		asked = asked,
		changes = changes,
	}
end

return HeldScene
