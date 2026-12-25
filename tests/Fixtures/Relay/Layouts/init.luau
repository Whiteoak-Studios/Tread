--[[
    The relay's seeded layouts through its harness, in process or on stand-in
    workers: idle players and the wide field here, the fights, the crowds and
    the harness on workers merged on from the files beside it
--]]

--!strict
local Fights = require("./Layouts/Fights")
local Merge = require("../../../src/Functions/Merge")
local Scene = require("./Layouts/Scene")
local Types = require("./Config/Types/Layouts")
local Workers = require("./Layouts/Workers")

-- The digests each layout gives, which change only with what a viewer is sent. They rest on the order Luau walks
-- the states table in, which the relay's own order follows
-- Codec 2 changed only the leading version in each keyframe. The digest includes the full bytes as sent.
local EXPECTED: { [string]: string } = {
	idle = "644ad0aca8a138862115138d0e8329089dc18bef28d7771215b6ee41cdf4e842",
	fight = "c2534e14a5d5cdf1c7020c5359c420006c7e52be56058e2a219e467503e7794a",
	field = "17867b87862924a58dd7b151425a02f230049ab3b5a41ee0732e8ed5e0ea9dfe",
	taps = "38a6f46405e242d51ccb33bb05896cf39a2cf726436f56b791ce25d60864722b",
	bands = "62a6ee17a04fd5130e7b39865598a336d33b3086e6b100a040c4eebaddc2dccc",
	crowd = "293dc16d233a4db5912c983a03d34f4b7d9574afe8bf17f99214fca16a985ae1",
}
local NEAR: number = 250 -- A phone's render distance, which some viewers set
local FULL: number = Scene.FULL

-- The idle layout: players standing still in a square, some pairs hidden and every fourth viewer at NEAR
local IDLE_SEED: number = 101
local IDLE_VIEWERS: number = 40
local IDLE_SPREAD: number = 600
local IDLE_RUNS: number = 30 -- Past a second, so the still repeat comes round
local IDLE_HIDDEN: number = 0.1 -- The share of pairs anti-ESP hides
local IDLE_NEAR_EVERY: number = 4

-- The wide field: players crossing a map of sleepers, NPCs and bodies, pairs coming into range and leaving it
local FIELD_SEED: number = 303
local FIELD_VIEWERS: number = 40
local FIELD_SPREAD: number = 3000 -- The square the players start in
local FIELD_STEP: number = 20 -- Studs a player crosses a run, 400 a second
local FIELD_SLEEPERS: number = 400
local FIELD_SLEEPER_SPREAD: number = 6000
local FIELD_OTHERS: number = 10 -- NPCs, and as many bodies
local FIELD_OTHER_SPREAD: number = 4000
local FIELD_RUNS: number = 60
local FIELD_SWAP_RUN: number = 30 -- The run some sleepers go and as many come
local FIELD_SWAPPED: number = 20
local FIELD_RIM_FAR_RUN: number = 20 -- The run the rim viewer's distance goes to FULL, and back to NEAR
local FIELD_RIM_NEAR_RUN: number = 40
local FIELD_JUMP_RUN: number = 45 -- The run some players jump out of every pair's range at once
local FIELD_JUMPERS: number = 4
local FIELD_JUMP: number = 5000 -- Studs along x, away from the field's middle and inside the play bound

-- Bodies on the field's edges: the play bound's corner, the rim of a NEAR viewer and the rim of relevancy.leave
local BOUND: number = 8192 -- Constants.PLAY_BOUND
local CORNER: vector = vector.create(8000, 0, 8000)
local RIM: vector = vector.create(-4000, 0, 0)
local EDGE: vector = vector.create(0, 0, -6000)
local EDGE_START: number = 1100 -- Studs out the edge player starts, then walks in past the enter radius and back
local EDGE_IN: number = 940
local EDGE_WALK: number = 5

export type Result = Types.Result
type Generator = Scene.Generator
type Layout = Scene.Layout

local begin = Scene.begin
local farDrawn = Scene.farDrawn
local finish = Scene.finish
local follow = Scene.follow
local generator = Scene.generator
local join = Scene.join
local lookOf = Scene.lookOf
local shuffle = Scene.shuffle
local step = Scene.step
local within = Scene.within

local Layouts = {
	EXPECTED = EXPECTED,
}

-- Players standing still in a square, every fourth at a phone's render distance
function Layouts.idle(workers: number?): Result
	local layout: Layout = begin(workers)
	local random: Generator = generator(IDLE_SEED)

	for index: number = 1, IDLE_VIEWERS do
		local client: any = join(layout, `Idle{index}`, within(random, vector.zero, IDLE_SPREAD), true)
		layout.harness.states[client.viewer.slot].facing = random() * 2 * math.pi

		if index % IDLE_NEAR_EVERY == 0 then
			layout.Harness.Relay.setDistance(client.viewer.key, NEAR)
		end
	end

	shuffle(layout, random, IDLE_HIDDEN)
	follow(layout)

	for run: number = 1, IDLE_RUNS do
		step(layout, run)
	end

	return finish(layout)
end

-- Players crossing a map of sleepers, NPCs and bodies, with bodies on the play bound and on viewers' rims
function Layouts.field(workers: number?): Result
	local layout: Layout = begin(workers)
	local harness: any = layout.harness
	local random: Generator = generator(FIELD_SEED)

	local headings: { vector } = {}
	for index: number = 1, FIELD_VIEWERS do
		local client: any = join(layout, `Field{index}`, within(random, vector.zero, FIELD_SPREAD), true)
		local facing: number = random() * 2 * math.pi
		harness.states[client.viewer.slot].facing = facing
		headings[index] = lookOf(facing) * FIELD_STEP
	end

	local sleepers: { number } = {}
	for _ = 1, FIELD_SLEEPERS do
		table.insert(sleepers, harness:spawn("Sleeper", within(random, vector.zero, FIELD_SLEEPER_SPREAD)))
	end

	for _ = 1, FIELD_OTHERS do
		harness:spawn("Npc", within(random, vector.zero, FIELD_OTHER_SPREAD))
		harness:spawn("Body", within(random, vector.zero, FIELD_OTHER_SPREAD))
	end

	-- The corner of the play bound, where the outermost bodies stand on it
	join(layout, "Corner", CORNER, false)
	harness:spawn("Sleeper", vector.create(BOUND, 0, BOUND))
	harness:spawn("Sleeper", vector.create(BOUND, 0, CORNER.z - NEAR * 2))
	harness:spawn("Sleeper", vector.create(CORNER.x - NEAR * 2, 0, BOUND))
	harness:spawn("Player", vector.create(BOUND, 0, CORNER.z))

	-- A NEAR viewer with a sleeper and an NPC exactly on its rim
	local rim: any = join(layout, "Rim", RIM, false)
	layout.Harness.Relay.setDistance(rim.viewer.key, NEAR)
	harness:spawn("Sleeper", RIM + vector.create(NEAR, 0, 0))
	harness:spawn("Npc", RIM + vector.create(0, 0, NEAR))

	-- A viewer a player walks in on past the enter radius, then back out to stand exactly at relevancy.leave
	join(layout, "Edge", EDGE, false)
	local edge: number = harness:spawn("Player", EDGE + vector.create(0, 0, EDGE_START))

	for run: number = 1, FIELD_RUNS do
		for index: number, client: any in layout.clients do
			local slot: number? = client.viewer.slot
			if slot ~= nil and index <= FIELD_VIEWERS then
				harness.states[slot].position += headings[index]
			end
		end

		local walked: number = harness.states[edge].position.z - EDGE.z
		if run <= (EDGE_START - EDGE_IN) / EDGE_WALK then
			harness.states[edge].position -= vector.create(0, 0, EDGE_WALK)
		elseif walked < FULL then
			harness.states[edge].position += vector.create(0, 0, math.min(EDGE_WALK, FULL - walked))
		end

		if run == FIELD_RIM_FAR_RUN then
			layout.Harness.Relay.setDistance(rim.viewer.key, FULL)
		elseif run == FIELD_RIM_NEAR_RUN then
			layout.Harness.Relay.setDistance(rim.viewer.key, NEAR)
		end

		-- Some sleepers go, some of them tracked, and as many come elsewhere, so the states' walk changes
		if run == FIELD_SWAP_RUN then
			for index: number = 1, FIELD_SWAPPED do
				harness:despawn(sleepers[index * 7])
				harness:spawn("Sleeper", within(random, vector.zero, FIELD_SLEEPER_SPREAD))
			end
		end

		-- Some players jump far out in one run, so every pair of theirs leaves range at once, many of them for cells
		-- past those the viewer's distance spans
		if run == FIELD_JUMP_RUN then
			for index: number = 1, FIELD_JUMPERS do
				local state: any = harness.states[layout.clients[index].viewer.slot]
				local away: number = state.position.x < 0 and -FIELD_JUMP or FIELD_JUMP
				state.position += vector.create(away, 0, 0)
			end
		end

		follow(layout)
		if run == FIELD_JUMP_RUN then
			layout.result.jumped = farDrawn(layout)
		end

		step(layout, run)
		if run == FIELD_JUMP_RUN then
			layout.result.stale = farDrawn(layout)
		end
	end

	return finish(layout)
end

-- Every member a part lists is defined with its signature, and every member a file defines is listed
local _: Types.Own, _: Types.Fights, _: Types.Workers = Layouts, Fights, Workers
local _: typeof(Layouts), _: typeof(Fights), _: typeof(Workers) =
	Layouts :: Types.Own, Fights :: Types.Fights, Workers :: Types.Workers

-- Each sibling's members join the module's table, and a name defined twice stops the load
Merge(Layouts, { Fights, Workers }, "Layouts")

return Layouts :: Types.Layouts
