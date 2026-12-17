--[[
    A real player's pair is timed through the probe's own look: each reveal
    seen, cleared and sent on its ticks, seeking its target on sent ticks,
    while the episodes and a bot's rays come out as with no timing at all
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
local TARGET_SLOT: number = 5
local SIZE: any = Vector3.new(2.78, 5, 2.78) -- Frontier Zero's standing hull
local EYE: number = 4.17 -- Studs from the feet to the standing eye
local VIEWER_FEET: any = Vector3.new(0, 0, 0)
local BOT_FEET: any = Vector3.new(10, 0, 0) -- Beside the real player, so each ray's origin says whose test cast it
local TARGET_FEET: any = Vector3.new(0, 0, -30)
local AT: number = 10 -- os.clock at tick 0's PreSimulation
local SHARED: number = 1000 -- GetServerTimeNow then
local SEND: number = 0.02 -- Seconds from each frame's PreSimulation to its first sink
local AHEAD: number = 20 -- Sent ticks after its own a reveal not yet seen tests its target on, the dev place's
local HULL_POINTS: number = 9 -- The hull set's center and eight corners
local FIRST_OPEN: number = 2 -- Rays on a tick every ray is open on: each set's first, at which its test stops

-- Script d's ticks by what the rays meet: unsent with every ray blocked, unsent with every ray open, and sent ticks
-- its first reveal sought its unseen target on, its own and the two after it
local CLOSED_UNSENT: number = 3
local OPEN_UNSENT: number = 2
local SOUGHT: number = 3

-- One relay tick of the target: whether both viewers are sent it, whether every ray to it is open, anti-ESP's reason
type Step = { sent: boolean, open: boolean, reason: string }

-- A scripted pair: its first tick, its steps, and the known answer, each reveal's sent, seen and cleared ticks with the
-- reason it was cleared under, seen nil for one never seen
type Script = {
	name: string,
	first: number,
	steps: { Step },
	reveals: { { tick: number, seen: number?, cleared: number, reason: string } },
}

-- A tick the target is unsent on
local function unsent(open: boolean, reason: string): Step
	return { sent = false, open = open, reason = reason }
end

-- A tick the target is sent on
local function sent(open: boolean, reason: string): Step
	return { sent = true, open = open, reason = reason }
end

-- Steps run in order, each list given repeated as many times as its count
local function steps(...: { any }): { Step }
	local made: { Step } = {}
	for _, run: { any } in { ... } do
		for _ = 1, run[1] do
			table.insert(made, run[2])
		end
	end

	return made
end

local CLOSED_HIDDEN: Step = unsent(false, "Hidden")

local SCRIPTS: { Script } = {
	{
		-- a) Visible from 10, cleared at 11 since the Hidden at 9 after a clear at 8, sent at 12
		name = "a",
		first = 8,
		steps = steps(
			{ 1, unsent(false, "Clear") },
			{ 1, CLOSED_HIDDEN },
			{ 1, unsent(true, "Hidden") },
			{ 1, unsent(true, "Clear") },
			{ 1, sent(false, "Clear") }
		),
		reveals = { { tick = 12, seen = 10, cleared = 11, reason = "Clear" } },
	},
	{
		-- b) Sent at 12 with nothing visible, then found on the sent tick 14
		name = "b",
		first = 9,
		steps = steps({ 3, CLOSED_HIDDEN }, { 2, sent(false, "Clear") }, { 1, sent(true, "Clear") }),
		reveals = { { tick = 12, seen = 14, cleared = 12, reason = "Clear" } },
	},
	{
		-- c) Sent at 12 and never visible on it or the AHEAD sent ticks after it, so the open 33 is past its seeking
		name = "c",
		first = 9,
		steps = steps({ 3, CLOSED_HIDDEN }, { AHEAD + 1, sent(false, "Clear") }, { 1, sent(true, "Clear") }),
		reveals = { { tick = 12, seen = nil, cleared = 12, reason = "Clear" } },
	},
	{
		-- c, at its edge) Found on 32, the last of the AHEAD sent ticks after 12
		name = "c at its edge",
		first = 9,
		steps = steps({ 3, CLOSED_HIDDEN }, { AHEAD, sent(false, "Clear") }, { 1, sent(true, "Clear") }),
		reveals = { { tick = 12, seen = 32, cleared = 12, reason = "Clear" } },
	},
	{
		-- d) Sent at 12 unseen and hidden again at 15, though visible on 15 and 16 and on the sent 18 after 17's reveal
		name = "d",
		first = 9,
		steps = steps(
			{ 3, CLOSED_HIDDEN },
			{ 3, sent(false, "FailOpen") },
			{ 2, unsent(true, "Hidden") },
			{ 1, sent(false, "FailOpen") },
			{ 1, sent(true, "FailOpen") }
		),
		reveals = {
			{ tick = 12, seen = nil, cleared = 12, reason = "FailOpen" },
			{ tick = 17, seen = 15, cleared = 17, reason = "FailOpen" },
		},
	},
	{
		-- e) Failed open at the send, and found on the sent tick after it
		name = "e",
		first = 9,
		steps = steps({ 3, CLOSED_HIDDEN }, { 1, sent(false, "FailOpen") }, { 1, sent(true, "FailOpen") }),
		reveals = { { tick = 12, seen = 13, cleared = 12, reason = "FailOpen" } },
	},
	{
		-- f) Cleared at 11 while the relay left the viewer, so sent only at 12
		name = "f",
		first = 9,
		steps = steps({ 2, CLOSED_HIDDEN }, { 1, unsent(false, "Clear") }, { 1, sent(false, "Clear") }, {
			1,
			sent(true, "Clear"),
		}),
		reveals = { { tick = 12, seen = 13, cleared = 11, reason = "Clear" } },
	},
	{
		-- g) Visible first on the reveal's own tick, and on the sent tick after it
		name = "g",
		first = 9,
		steps = steps({ 3, CLOSED_HIDDEN }, { 2, sent(true, "Clear") }),
		reveals = { { tick = 12, seen = 12, cleared = 12, reason = "Clear" } },
	},
}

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

-- A watch of a viewer, timed when asked, as the probe makes one for a real player
local function watchOf(Reveals: any, name: string, real: boolean, viewer: any, timed: boolean): any
	local held: { [number]: number } = {}

	return {
		key = name,
		name = name,
		real = real,
		character = function (): any
			return viewer
		end,
		held = held,
		bodies = {},
		hulls = {},
		viewing = timed and Reveals.viewing(held) or nil,
		stop = function () end,
	}
end

--[[
    Runs a script's ticks through the look for a real player, timed or not,
    and a bot beside it, each tick stamped first as the probe's first sink
    stamps it, giving the look's context and the rays each viewer's tests cast
--]]

local function run(Reveals: any, script: Script, timed: boolean): (any, { [string]: number })
	local viewer: any = character(nil, VIEWER_SLOT, VIEWER_FEET)
	local bot: any = character(nil, BOT_SLOT, BOT_FEET)
	local target: any = character("Target", TARGET_SLOT, TARGET_FEET)

	local rays: { [string]: number } = { real = 0, bot = 0 }
	local current: Step = script.steps[1]
	local looking: any = {
		targets = { viewer, bot, target },
		blocked = function (origin: vector, _: vector): boolean
			local whose: string = origin.x > BOT_FEET.X / 2 and "bot" or "real"
			rays[whose] += 1

			return not current.open
		end,
		enter = ENTER,
		found = {},
		body = Reveals.sighting("body"),
		hull = Reveals.sighting("hull"),
		reason = function (_: any, _: number): string
			return current.reason
		end,

		-- The relay holds the target as the step does, as each watch's hold is set
		isSent = function (_: any, _: number): boolean
			return current.sent
		end,

		timing = Reveals.timing(RADIUS, INTERVAL, true),
		checked = 0,
		apart = 0,
	}

	local watches: { any } =
		{ watchOf(Reveals, "Viewer", true, viewer, timed), watchOf(Reveals, "Bot", false, bot, false) }
	for index: number, step: Step in script.steps do
		local tick: number = script.first + index - 1
		local at: number = AT + tick * INTERVAL
		local shared: number = SHARED + tick * INTERVAL
		current = step
		Reveals.stamp(looking.timing, tick, at, shared, at + SEND, shared + SEND)

		for _, watch: any in watches do
			watch.held[TARGET_SLOT] = step.sent and GENERATION or nil
			Reveals.look(looking, watch, tick)
		end
	end

	return looking, rays
end

-- Why a run's reveals differ from its script's, or nil
local function mismatch(script: Script, reveals: { any }): string?
	if #reveals ~= #script.reveals then
		return `Script {script.name} made {#reveals} reveals, not {#script.reveals}`
	end

	for index: number, want: { tick: number, seen: number?, cleared: number, reason: string } in script.reveals do
		local got: any = reveals[index]
		if
			got.tick ~= want.tick
			or got.seen ~= want.seen
			or got.cleared ~= want.cleared
			or got.reason ~= want.reason
		then
			local read: string = `sent {got.tick}, seen {got.seen}, cleared {got.cleared} under {got.reason}`
			local wanted: string = `sent {want.tick}, seen {want.seen}, cleared {want.cleared} under {want.reason}`
			return `Script {script.name}'s reveal {index} was {read}, not {wanted}`
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local services: any = dev.game:GetService("ServerScriptService")
	local Reveals: any = dev.require(services.Server.Reveals)

	-- Started for its aim points, which both the exact test and the timing's own read
	local harness: any = dev.require(services.Fixtures.AntiEsp.Harness).new()
	local points: number = #harness.server.antiEsp.aim.Stand

	-- 1) Each script's reveals, timed through the look
	for _, script: Script in SCRIPTS do
		local looking: any = run(Reveals, script, true)
		local failure: string? = mismatch(script, looking.timing.reveals)
		if failure then
			return false, failure
		end
	end

	-- 2) Script d with the real player timed and not: every episode either viewer counted the same, the bot's rays and
	-- the untimed player's only the exact tests' on the unsent ticks, every ray of both sets on the three closed ones
	-- and the first of each on the two open ones, and the timed player's those and every body point's on the three
	-- sent ticks its first reveal sought on before the hide
	local script: Script = SCRIPTS[5]
	local timedLook: any, timedRays: { [string]: number } = run(Reveals, script, true)
	local plainLook: any, plainRays: { [string]: number } = run(Reveals, script, false)
	local exact: number = CLOSED_UNSENT * (points + HULL_POINTS) + OPEN_UNSENT * FIRST_OPEN
	local sought: number = exact + SOUGHT * points

	local timedEpisodes: { string } = {}
	local plainEpisodes: { string } = {}
	for _, episode: any in timedLook.found do
		table.insert(timedEpisodes, `{Reveals.describe(episode)}, ended {episode.ended} under {episode.endReason}`)
	end

	for _, episode: any in plainLook.found do
		table.insert(plainEpisodes, `{Reveals.describe(episode)}, ended {episode.ended} under {episode.endReason}`)
	end

	local timedText: string = table.concat(timedEpisodes, "\n")
	local plainText: string = table.concat(plainEpisodes, "\n")
	if #plainEpisodes == 0 then
		return false, `Script {script.name} counted no episode, so it shows nothing of them`
	elseif timedText ~= plainText then
		return false, `Timed, the episodes read:\n{timedText}\nnot, as with no timing:\n{plainText}`
	elseif timedRays.bot ~= exact or plainRays.bot ~= exact then
		return false, `The bot cast {timedRays.bot} rays beside a timed player and {plainRays.bot} without, not {exact}`
	elseif plainRays.real ~= exact or timedRays.real ~= sought then
		return false, `The player cast {timedRays.real} rays timed and {plainRays.real} not, not {sought} and {exact}`
	elseif #plainLook.timing.reveals ~= 0 then
		return false, `With no player timed the window made {#plainLook.timing.reveals} reveals`
	end

	return true, nil
end
