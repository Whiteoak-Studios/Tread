--[[
    The relay's layouts whose bodies scuffle: the fight, the fight with tap
    sinks and a moderator, and the banded crowd with and without its crowd
    cap, each digesting every block, frame and keyframe it sends
--]]

--!strict
local Fights = {}

local Bands = require("../Bands")
local Scene = require("./Scene")
local Types = require("../Config/Types/Layouts")

local FULL: number = Scene.FULL

-- The fight: every pair relevant, every body moving and turning, hides reshuffled every few runs
local FIGHT_SEED: number = 202
local FIGHT_VIEWERS: number = 40
local FIGHT_CENTER: vector = vector.create(-192, 0, -192) -- Where cells of relevancy.leave from the play bound meet
local FIGHT_SPREAD: number = 100
local FIGHT_RUNS: number = 40
local FIGHT_STEP: number = 0.8 -- Studs a body may move along each axis a run, 16 a second
local FIGHT_HIDDEN: number = 0.2
local FIGHT_SHUFFLE: number = 5 -- Runs between reshuffles of the hidden pairs
local FIGHT_JUMP: number = 0.05 -- A body's chance of a jump a run

-- The tapped fight: sinks on some viewers and a moderator watching the first, so its copies and withheld block go
local TAPS_SEED: number = 404
local TAPS_VIEWERS: number = 30
local TAPS_CENTER: vector = vector.create(808, 0, 808)
local TAPS_SPREAD: number = 80
local TAPS_RUNS: number = 30
local TAPS_SINKS: number = 3 -- The first this many viewers, and the moderator, are observed
local TAPS_TARGET_HIDDEN: number = 0.3 -- The share of the target's pairs hidden, which its watcher is sent withheld
local MODERATOR_AT: vector = vector.create(3000, 0, 3000)
local WATCH_FROM: number = 5
local WATCH_UNTIL: number = 25

-- The banded crowd: the dev place's three bands over a square wider than the last edge, every third viewer zoomed,
-- hides reshuffled every few runs, NPCs on the move, and a moderator watching a zoomed viewer for part of the runs
local BANDS_SEED: number = 505
local BANDS_VIEWERS: number = 36
local BANDS_CENTER: vector = vector.create(500, 0, -500)
local BANDS_SPREAD: number = 1400 -- Studs across the square, so pairs stand in every band and some past relevancy
local BANDS_RUNS: number = 30
local BANDS_STEP: number = 6 -- Studs a body may move along each axis a run, 120 a second, so pairs cross edges
local BANDS_ZOOM_EVERY: number = 3
local BANDS_NPCS: number = 6
local BANDS_HIDDEN: number = 0.2
local BANDS_SHUFFLE: number = 5

-- The capped crowd: the banded crowd's runs under a crowd cap of 8, the rest aiming for 10 Hz, half the first band's
local CROWD_SIZE: number = 8
local CROWD_RATE: number = 10
local CROWD_FLOOR: number = 5

type Generator = Scene.Generator
type Layout = Scene.Layout
type Result = Types.Result

local add = Scene.add
local begin = Scene.begin
local finish = Scene.finish
local follow = Scene.follow
local generator = Scene.generator
local join = Scene.join
local scuffle = Scene.scuffle
local shuffle = Scene.shuffle
local step = Scene.step
local within = Scene.within

-- Every pair relevant, every body moving and turning, the hides reshuffled every few runs
function Fights.fight(workers: number?): Result
	local layout: Layout = begin(workers)
	local random: Generator = generator(FIGHT_SEED)

	for index: number = 1, FIGHT_VIEWERS do
		join(layout, `Fight{index}`, within(random, FIGHT_CENTER, FIGHT_SPREAD), true)
	end

	for run: number = 1, FIGHT_RUNS do
		if run % FIGHT_SHUFFLE == 1 then
			shuffle(layout, random, FIGHT_HIDDEN)
		end

		scuffle(layout, random, FIGHT_STEP, FIGHT_JUMP)
		follow(layout)
		step(layout, run)
	end

	return finish(layout)
end

-- A tapped fight: sinks on some viewers, and a moderator watching the first so its copies and withheld block go
function Fights.taps(workers: number?): Result
	local layout: Layout = begin(workers)
	local harness: any = layout.harness
	local random: Generator = generator(TAPS_SEED)

	for index: number = 1, TAPS_VIEWERS do
		join(layout, `Tapped{index}`, within(random, TAPS_CENTER, TAPS_SPREAD), true)
	end

	local target: any = layout.clients[1]
	local moderator: any = join(layout, "Moderator", MODERATOR_AT, false)

	-- On workers the target's view is made first and a spare one next, at the distance every view has, so the
	-- fewest-views rule puts the moderator on another worker than its target from 2 workers on
	if workers then
		layout.Harness.Relay.setDistance(target.viewer.key, FULL)
		layout.Harness.Relay.setDistance({ Name = "Spare" }, FULL)
	end

	shuffle(layout, random, FIGHT_HIDDEN)
	for _, other: any in layout.clients do
		local slot: number? = other.viewer.slot
		if other ~= target and slot ~= nil and random() < TAPS_TARGET_HIDDEN then
			harness:hide(target, slot, true)
		end
	end

	-- Each sink's frames kept by its viewer, since the taps hand frames out in no fixed order
	local observed: { any } = { moderator }
	for index: number = 1, TAPS_SINKS do
		table.insert(observed, layout.clients[index])
	end

	local frames: { [string]: { buffer } } = {}
	local stops: { () -> () } = {}
	for _, client: any in observed do
		local name: string = layout.names[client.viewer.key]
		frames[name] = {}
		table.insert(
			stops,
			layout.Harness.Taps.observe(client.viewer.key, function (_: number, data: buffer)
				table.insert(frames[name], data)
			end)
		)
	end

	for run: number = 1, TAPS_RUNS do
		if run == WATCH_FROM then
			harness:watch(moderator, target)
		elseif run == WATCH_UNTIL then
			harness:watch(moderator, nil)
		end

		scuffle(layout, random, FIGHT_STEP, FIGHT_JUMP)
		follow(layout)
		step(layout, run)

		for _, client: any in observed do
			local name: string = layout.names[client.viewer.key]
			for _, frame: buffer in frames[name] do
				add(layout, "frame", name, frame)
				layout.result.frames += 1
			end

			table.clear(frames[name])
		end
	end

	for _, stop: () -> () in stops do
		stop()
	end

	return finish(layout)
end

-- Gives a server table the three bands and the capped crowd's cap, as a harness's tweak takes it
local function capped(shared: any, server: any)
	Bands.three(shared, server)
	server.tiers.crowd = { size = CROWD_SIZE, rate = CROWD_RATE, floor = CROWD_FLOOR }
end

--[[
    The banded crowd's runs on a harness whose tables tweak gives, with
    the crowd cap Relay.setCrowd takes off before the first run when lifted
--]]

local function banded(workers: number?, tweak: (shared: any, server: any) -> (), lifted: boolean): Result
	local layout: Layout = begin(workers, tweak)
	local harness: any = layout.harness
	if lifted then
		layout.Harness.Relay.setCrowd(nil)
	end

	local random: Generator = generator(BANDS_SEED)

	for index: number = 1, BANDS_VIEWERS do
		local client: any = join(layout, `Banded{index}`, within(random, BANDS_CENTER, BANDS_SPREAD), true)
		harness.states[client.viewer.slot].facing = random() * 2 * math.pi
		client.viewer.zoomed = index % BANDS_ZOOM_EVERY == 0
	end

	local npcs: { number } = {}
	for _ = 1, BANDS_NPCS do
		table.insert(npcs, harness:spawn("Npc", within(random, BANDS_CENTER, BANDS_SPREAD)))
	end

	-- The first zoomed viewer, so the moderator's copies carry what the zoom changed
	local target: any = layout.clients[BANDS_ZOOM_EVERY]
	local moderator: any = join(layout, "Moderator", BANDS_CENTER, false)

	for run: number = 1, BANDS_RUNS do
		if run % BANDS_SHUFFLE == 1 then
			shuffle(layout, random, BANDS_HIDDEN)
		end

		if run == WATCH_FROM then
			harness:watch(moderator, target)
		elseif run == WATCH_UNTIL then
			harness:watch(moderator, nil)
		end

		for _, slot: number in npcs do
			local stride: vector =
				vector.create((random() - 0.5) * 2 * BANDS_STEP, 0, (random() - 0.5) * 2 * BANDS_STEP)
			harness.states[slot].position += stride
		end

		scuffle(layout, random, BANDS_STEP, FIGHT_JUMP)
		follow(layout)
		step(layout, run)
	end

	return finish(layout)
end

-- A crowd over every band of the dev place's three, some viewers zoomed, NPCs moving, and a moderator watching one
function Fights.bands(workers: number?): Result
	return banded(workers, Bands.three, false)
end

--[[
    The banded crowd under a crowd cap of 8, so most viewers' rest aim for
    half the first band's rate, or with that cap lifted by Relay.setCrowd
    before the first run, which must give the banded crowd's own digest
--]]

function Fights.crowd(workers: number?, lifted: boolean?): Result
	return banded(workers, capped, lifted == true)
end

return Fights
