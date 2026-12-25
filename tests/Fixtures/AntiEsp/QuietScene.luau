--[[
    The quiet case's seeded scene: two sides alike of the same bodies, teams
    and wall, the generator both draw from, and the world's changes between
    runs and inside a hold, which the model of the pairs keeps till release
--]]

--!strict
local Twins = require("./Twins")

local SEED: number = 20261118 -- Park and Miller's generator's start, any whole number from 1 below its modulus
local EVENTS: number = 14 -- A change to the world is one of the first five of these, or none
local STRAY: number = 21 -- Studs a step moves a body across each axis, centered on 0
local REACH: number = 500 -- Studs from the origin a body may stray to, inside the play bound
local PATTERNS: number = 4 -- The modes a step picks from, the last two both the pattern
local OFFSETS: number = Twins.offsets
local UNTEAMED: number = 3 -- One team change in this many takes the team away, the rest give red or blue
local TEAMS: number = 2 -- Red and blue, which a team change picks between
local RED: number = 1
local BLUE: number = 2
local GREEN: number = 3 -- The captain's and its mate's, which nothing changes

-- Each body by its name and kind, where it starts, and whether it is a viewer
local BODIES: { Twins.Body } = {
	{ name = "First", kind = "Player", at = vector.create(0, 0, 0), sees = true },
	{ name = "Second", kind = "Player", at = vector.create(40, 0, 0), sees = true },
	{ name = "Far", kind = "Player", at = vector.create(0, 0, 300), sees = true },
	{ name = "Captain", kind = "Player", at = vector.create(-40, 0, 20), sees = true },
	{ name = "Mate", kind = "Player", at = vector.create(-50, 0, 30), sees = false },
	{ name = "Near", kind = "Player", at = vector.create(0, 0, -30), sees = false },
	{ name = "Wanderer", kind = "Player", at = vector.create(-60, 0, -80), sees = false },
	{ name = "Distant", kind = "Player", at = vector.create(0, 0, -400), sees = false },
	{ name = "Guard", kind = "Npc", at = vector.create(20, 0, -20), sees = false },
	{ name = "Sleeper", kind = "Sleeper", at = vector.create(-20, 0, -40), sees = false },
	{ name = "Body", kind = "Body", at = vector.create(30, 0, -60), sees = false },
}

local SLEEPS: { string } = { "Near", "Wanderer", "Sleeper" } -- The bodies a change may put to sleep or wake
local STILL: { [string]: boolean } = { Captain = true, Mate = true } -- Never moved, nor given a life, team or sleep

type Side = Twins.Side

-- What the plain side's last ask about a pair left it with
export type Seen = {
	round: number,
	life: number,
	lying: boolean,
}

-- The scene a case runs: its generator, its two sides, the slots its runs ask about, and its model of the pairs
export type Scene = {
	roll: (count: number) -> number,
	plain: Side,
	marked: Side,
	both: (change: (built: Side) -> ()) -> (),
	asked: { number }, -- Every body's slot, the same on both sides, then the free one, in the order each run asks
	movable: { number },
	captain: number,
	mateOnly: { number },
	nothing: { number },
	lastAsks: { { [number]: Seen } }, -- What the plain side's asks left each pair, by the viewer's place and the slot
	lives: { [number]: number }, -- Each slot's new lives
	holding: boolean, -- Whether a hold is out, which a case sets as it takes and releases one
	pending: { () -> () }, -- Model changes a hold keeps until its release, as anti-ESP keeps the changes they follow
	leavesHeld: number, -- The viewers that left inside a hold
	leave: (index: number) -> (),
	happen: (event: number, slot: number) -> (),
	change: () -> (),
}

local QuietScene = {}

QuietScene.events = EVENTS

--[[
    The scene built afresh from its seed on a case's lying share, both
    sides given their teams, with the free slot asked about last
--]]

function QuietScene.new(free: number, lyingShare: number): Scene
	local roll: (count: number) -> number = Twins.generator(SEED)
	local walls: Twins.Walls = Twins.walls()
	local plain: Side = Twins.side(BODIES, walls, lyingShare)
	local marked: Side = Twins.side(BODIES, walls, lyingShare)

	--[[
	    One change made the same on both sides, the plain side first
	--]]

	local function both(change: (built: Side) -> ())
		change(plain)
		change(marked)
	end

	both(function (built: Side)
		built.AntiEsp.setTeam(built.slots.First, RED)
		built.AntiEsp.setTeam(built.slots.Near, RED)
		built.AntiEsp.setTeam(built.slots.Second, BLUE)
		built.AntiEsp.setTeam(built.slots.Wanderer, BLUE)
		built.AntiEsp.setTeam(built.slots.Captain, GREEN)
		built.AntiEsp.setTeam(built.slots.Mate, GREEN)
	end)

	-- Every body's slot, the same on both sides, then the free one, in the order each run asks
	local asked: { number } = {}
	local movable: { number } = {}
	for _, body: Twins.Body in BODIES do
		table.insert(asked, plain.slots[body.name])

		if not STILL[body.name] then
			table.insert(movable, plain.slots[body.name])
		end
	end
	table.insert(asked, free)

	-- What the plain side's asks left each pair with, by the viewer's place and the slot, and each slot's new lives
	local lastAsks: { { [number]: Seen } } = {}
	for index: number = 1, #plain.viewers do
		lastAsks[index] = {}
	end

	local lives: { [number]: number } = {}
	for _, slot: number in asked do
		lives[slot] = 0
	end

	local pending: { () -> () } = {}
	local scene: Scene

	--[[
	    Makes a change to the model at once, or at the release of the hold
	    that is out
	--]]

	local function later(update: () -> ())
		if scene.holding then
			table.insert(pending, update)
		else
			update()
		end
	end

	--[[
	    A viewer leaves on both sides, and the model forgets its pairs
	--]]

	local function leave(index: number)
		both(function (built: Side)
			built.AntiEsp.leave(built.viewers[index].key)
		end)

		later(function ()
			table.clear(lastAsks[index])
		end)

		if scene.holding then
			scene.leavesHeld += 1
		end
	end

	--[[
	    One change to the world, the same on both sides, at once or at a
	    hold's release
	--]]

	local function happen(event: number, slot: number)
		local _, entry: any = plain.Slots.get(slot)

		-- The harness's new life takes every other free slot in turn, which a sleeper can't past the reserve
		if event == 0 and entry.kind ~= "Sleeper" then
			both(function (built: Side)
				built.harness:reborn(slot)
			end)

			later(function ()
				lives[slot] += 1
			end)
		elseif event == 1 then
			local sleeper: number = plain.slots[SLEEPS[roll(#SLEEPS) + 1]]
			local _, lying: any = plain.Slots.get(sleeper)
			local kind: string = lying.kind == "Sleeper" and "Player" or "Sleeper"

			both(function (built: Side)
				built.Slots.setEntry(sleeper, { kind = kind, rig = "A" })
			end)
		elseif event == 2 then
			local team: number? = nil
			if roll(UNTEAMED) ~= 0 then
				team = roll(TEAMS) == 0 and RED or BLUE
			end

			both(function (built: Side)
				built.AntiEsp.setTeam(slot, team)
			end)
		elseif event == 3 then
			both(function (built: Side)
				built.AntiEsp.moved(slot)
			end)
		elseif event == 4 then
			leave(roll(#plain.viewers) + 1)
		end
	end

	--[[
	    The world changed between runs, the same on both sides: one movable
	    body's change and stray step, then the wall's mode and offset
	--]]

	local function change()
		local event: number = roll(EVENTS)
		local slot: number = movable[roll(#movable) + 1]
		happen(event, slot)

		local stray: vector = vector.create(roll(STRAY) - STRAY // 2, 0, roll(STRAY) - STRAY // 2)
		local position: vector = plain.harness.states[slot].position + stray
		position = vector.create(math.clamp(position.x, -REACH, REACH), 0, math.clamp(position.z, -REACH, REACH))

		both(function (built: Side)
			built.harness:move(slot, position, built.viewerOf[slot])
		end)

		walls.mode = roll(PATTERNS)
		walls.offset = roll(OFFSETS)
	end

	scene = {
		roll = roll,
		plain = plain,
		marked = marked,
		both = both,
		asked = asked,
		movable = movable,
		captain = plain.slots.Captain,
		mateOnly = { plain.slots.Mate },
		nothing = {},
		lastAsks = lastAsks,
		lives = lives,
		holding = false,
		pending = pending,
		leavesHeld = 0,
		leave = leave,
		happen = happen,
		change = change,
	}

	return scene
end

return QuietScene
