--[[
    The probe's look checks each watched viewer's sent set against the
    relay's on every check-th relay tick alone, counting a set apart once
    when any target's reading differs, and asks only for the viewer it reads
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")

local Vector3: any = roblox.Vector3
local CFrame: any = roblox.CFrame

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local INTERVAL: number = 0.05 -- Seconds a relay tick, at the dev place's 20 a second
local ENTER: number = 950 -- Studs, the dev place's relevancy.enter
local GENERATION: number = 1
local VIEWER_SLOT: number = 1
local BOT_SLOT: number = 2
local SENT_SLOT: number = 5 -- A target the stand-in relay holds every viewer sent
local UNSENT_SLOT: number = 6 -- One it holds none sent
local SIZE: any = Vector3.new(2.78, 5, 2.78) -- Frontier Zero's standing hull
local EYE: number = 4.17 -- Studs from the feet to the standing eye
local CHECKS: number = 2 -- The check ticks each run covers: the check and twice it
local TARGETS: number = 2 -- The targets each viewer's set reads, the players

-- A stand-in character at its feet, a player's when named, its state the one the look reads
local function character(name: string?, slot: number, feet: any): any
	local center: any = feet + Vector3.new(0, SIZE.Y / 2, 0)
	local state: { [string]: any } = {
		root = feet,
		eye = feet + Vector3.new(0, EYE, 0),
		velocity = Vector3.zero,
		posture = "Stand",
		mode = "Ground",
		hullCenter = center,
		standingBox = { cframe = CFrame.new(center), size = SIZE },
	}

	return {
		player = name and { Name = name } or nil,
		_slot = slot,
		_generation = GENERATION,
		getState = function (_: any): { [string]: any }
			return state
		end,
	}
end

--[[
    Runs the look over the relay ticks from 1 to CHECKS check ticks for a
    viewer and a bot, each holding what the stand-in relay holds but the
    viewer on the tick given, which holds the unsent target sent, and gives
    the sets checked, those apart and each key the relay was asked about
--]]

local function run(Reveals: any, check: number, differ: number?): (number, number, { [any]: number })
	local viewer: any = character(nil, VIEWER_SLOT, Vector3.new(0, 0, 0))
	local bot: any = character(nil, BOT_SLOT, Vector3.new(10, 0, 0))
	local sentTarget: any = character("Sent", SENT_SLOT, Vector3.new(0, 0, -30))
	local unsentTarget: any = character("Unsent", UNSENT_SLOT, Vector3.new(5, 0, -30))

	local asked: { [any]: number } = {}
	local looking: any = {
		targets = { viewer, bot, sentTarget, unsentTarget },
		blocked = function (_: vector, _: vector): boolean
			return true
		end,
		enter = ENTER,
		found = {},
		body = Reveals.sighting("body"),
		hull = Reveals.sighting("hull"),
		reason = function (_: any, _: number): string
			return "Hidden"
		end,

		isSent = function (key: any, slot: number): boolean
			asked[key] = (asked[key] or 0) + 1
			return slot == SENT_SLOT
		end,

		timing = Reveals.timing(RADIUS, INTERVAL, true),
		checked = 0,
		apart = 0,
	}

	-- A keyframe with no characters, so each watch starts holding none
	local function keyframe(): { [string]: any }
		return { characters = {} }
	end

	local watches: { any } = {
		Reveals.watcher("Viewer", "Viewer", false, function (): any
			return viewer
		end, keyframe),
		Reveals.watcher("Bot", "Bot", false, function (): any
			return bot
		end, keyframe),
	}

	for tick: number = 1, CHECKS * check do
		for _, watch: any in watches do
			watch.held[SENT_SLOT] = GENERATION
			watch.held[UNSENT_SLOT] = nil
			if tick == differ and watch.key == "Viewer" then
				watch.held[UNSENT_SLOT] = GENERATION
			end

			Reveals.look(looking, watch, tick)
		end
	end

	return looking.checked, looking.apart, asked
end

-- Why a run's counts differ from the answer, or nil
local function wrong(label: string, checked: number, apart: number, asked: { [any]: number }, due: number): string?
	local sets: number = CHECKS * 2 -- Each check tick checks both viewers' sets
	if checked ~= sets or apart ~= due then
		return `{label}: {checked} sets checked and {apart} apart, not {sets} and {due}`
	end

	for key: any, count: number in asked do
		if key ~= "Viewer" and key ~= "Bot" then
			return `{label}: the relay was asked about {key}, which no watch is`
		elseif count ~= CHECKS * TARGETS then
			return `{label}: the relay was asked about {key} {count} times, not {CHECKS * TARGETS}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local services: any = dev.game:GetService("ServerScriptService")
	local Reveals: any = dev.require(services.Server.Reveals)
	local check: number = dev.require(services.Server.Config.Reveals).check

	-- Started for its aim points, which the exact test on each unsent target reads
	dev.require(services.Fixtures.AntiEsp.Harness).new()

	-- 1) Every reading the relay's: no set apart
	local checked: number, apart: number, asked: { [any]: number } = run(Reveals, check, nil)
	local failure: string? = wrong("Matching", checked, apart, asked, 0)
	if failure then
		return false, failure
	end

	-- 2) The viewer holding the unsent target sent on the first check tick: its set apart once
	checked, apart, asked = run(Reveals, check, check)
	failure = wrong("One target apart", checked, apart, asked, 1)
	if failure then
		return false, failure
	end

	-- 3) The same between check ticks counts nothing
	checked, apart, asked = run(Reveals, check, check + 1)
	failure = wrong("Apart between checks", checked, apart, asked, 0)
	if failure then
		return false, failure
	end

	return true, nil
end
