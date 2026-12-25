--[[
    An out-of-order series of renders keeps the clip's own platform frame
    and uses the named shapes of the client that plays it.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Clip = require("../../Fixtures/Playback/Clip")
local Harness = require("../../Fixtures/DevShared/Harness")
local Mount = require("../../Fixtures/DevShots/Mount")
local ZoneReads = require("../../Trials/ZoneReads")
local Zones = require("../../Trials/Zones")

local START: number = 100
local SLOT: number = 21
local TARGET: number = 9
local GENERATION: number = 1
local PLATFORM: number = 1
local RATE: number = 0.25 -- Studs a tick
local AT: vector = vector.create(1, 0.5, -1)
local STEEP: number = math.rad(80)
local LEAN: number = 20
local FRAMES: number = 12
local SEEK: { number } = { 2, 6, 9, 2 }
local POSTURES: { string } = { "Stand", "Crouch", "Downed" }
local CLOSE: number = 1e-5

local function posture(index: number): string
	return POSTURES[math.floor(index / (FRAMES / #POSTURES)) + 1]
end

local function path(tick: number, pressed: number?): any
	return roblox.Vector3.new(0, pressed and (tick - pressed) * RATE or 0, 0)
end

local function play(hits: any)
	local mounted: any = Mount.new({ hitShapes = hits })
	local rig: any = mounted.rig
	rig.handshake()
	rig.handle:addPlatform({
		id = PLATFORM,
		boxes = { { center = roblox.Vector3.zero, size = roblox.Vector3.new(8, 1, 8) } },
		path = path,
	})
	local clip: any = Clip.new(rig)
	local log: any = Clip.log(rig)
	local ticks: { buffer } = {
		clip.keyframe({
			tick = START,
			characters = {
				{
					slot = SLOT,
					generation = GENERATION,
					kind = "Player",
					record = { position = AT, platform = PLATFORM },
				},
			},
			platforms = { { id = PLATFORM, tick = START } },
		}),
	}

	for index: number = 0, FRAMES - 1 do
		local tick: number = START + index
		local record: any = {
			slot = SLOT,
			generation = GENERATION,
			position = AT,
			platform = PLATFORM,
			pitch = STEEP,
			lean = LEAN,
			word = clip.word({ mode = "Ground", posture = posture(index) }),
		}
		table.insert(
			ticks,
			clip.frame({
				tick = tick,
				blocks = { { tick = tick, records = { record } } },
				owner = { slot = TARGET, generation = GENERATION, state = clip.state(vector.zero, tick), lag = 0 },
			})
		)
	end

	local playback: any = rig.handle:play(ticks)
	assert(playback._world.hitShapes == hits, "Playback lost its hit shapes")
	local shapes: any = rig.globals.require(rig.tread.Step.Shapes)
	local engine: any = rig.globals.require(rig.tread.Step.Engine)
	for _, seek: number in SEEK do
		local count: number = #log.poses
		playback:render(seek / rig.shared.rates.relay)
		local drawn: any = log.since(count)[SLOT]
		local feet: vector = AT + vector.create(0, seek * RATE, 0)
		assert(drawn and drawn.position == feet and drawn.posture == posture(seek), `Bad pose at {seek}`)
		mounted.pose.posture, mounted.pose.mode = drawn.posture, drawn.mode
		mounted.pose.facing, mounted.pose.lean = drawn.facing, drawn.lean
		local placed: any = mounted.placed({ kind = "Player" }, drawn.position, drawn.pitch)
		local raw: any = hits[posture(seek)]
		local target: any = shapes.cross(raw)
		shapes.place(shapes.cross(raw, hits.bend), target, feet, 0, LEAN, STEEP)
		for name: string, zone: any in target.zones do
			local expected: any =
				{ from = engine.toVector3(zone.from), to = engine.toVector3(zone.to), radius = zone.radius }
			assert(
				ZoneReads.gap(expected, placed.zones[name]) < CLOSE,
				`Playback misplaced {name} after seek to {seek}`
			)
		end
	end
	playback:destroy()
end

return function (): (boolean, string?)
	local control: any = Harness.load().shared.hitShapes
	for _, allowance: number in { Zones.narrow, Zones.wide } do
		play(Zones.new(roblox.Vector3, control, allowance))
	end

	return true, nil
end
