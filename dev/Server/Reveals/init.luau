--[[
    G8's late reveals: each viewer's hold rebuilt from the relay tap, each
    unsent enemy tested at anti-ESP's body points and its hull's, episodes
    counted two ways, the reveal timing, and the doorway and window check
--]]

--!strict
--!native
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Engine = require(Packages.Tread.Step.Engine)
local Merge = require(Packages.Tread.Functions.Merge)

-- Requiring each finds the module the running server started: anti-ESP's verdicts each episode names, and the
-- relay's sent sets the probe checks its own against
local AntiEsp = require(Packages.Tread.Server.AntiEsp)
local Relay = require(Packages.Tread.Server.Relay)

local Common = require(script.Common)
local Draws = require(script.Draws)
local Episodes = require(script.Episodes)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Hold = require(script.Hold)
local Lines = require(script.Lines)
local Look = require(script.Look)
local Markers = require(script.Markers)
local Openings = require(script.Openings)
local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)
local Ticks = require(script.Ticks)
local TimingLine = require(script.TimingLine)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local VIEWERS: number = require(ServerScriptService.Server.Config.Reveals).viewers
local GROUP: string = require(ServerScriptService.Server.Config.Reveals).group
local TimingConfig = require(ServerScriptService.Server.Config.Reveals).timing

local ATTRIBUTE: string = TimingConfig.attribute
local WAIT: number = TimingConfig.wait
local PER_SECOND: number = TimingConfig.rate.perSecond
local BURST: number = TimingConfig.rate.burst

local VERSION: number = Tread.CODEC_VERSION
local SECONDS_PER_HOUR: number = 3600
local MILLISECONDS: number = Common.MILLISECONDS
local P95: number = Common.P95
local WORST: number = Common.WORST
local SEPARATOR: string = Common.SEPARATOR
local BODY_SET: string = Common.BODY_SET
local HULL_SET: string = Common.HULL_SET
local NAME: string = Common.NAME
local WINDOWS: number = 65535 -- The window numbers revealDrawn's u16 holds, counted from 1 so none is 0
local EVENT: string = "revealDrawn" -- The dev scope's event each real player's client reports its draws on

type Key = Types.Key
type Looking = Types.Looking
type Probe = Types.Probe
type Report = Types.Report
type Timing = Types.Timing
type Viewing = Types.Viewing
type Watch = Types.Watch

-- The types callers name through the module, which its types files hold
export type Held = Types.Held
export type Blocked = Types.Blocked
export type Episode = RevealShapes.Episode
export type Sighting = RevealShapes.Sighting
export type Pair = RevealShapes.Pair

local Window: number = 0 -- The newest window number given on this server, so a late report of an older one matches none
local Listening: (() -> ())? = nil -- Disconnects the one revealDrawn listener its SingleSync call holds, while a probe has it

local Reveals = {}

-- The samples added up
local function sum(samples: { number }): number
	local total: number = 0
	for _, value: number in samples do
		total += value
	end

	return total
end

--[[
    The G8 load's probe: from its start every real player with a character
    and the first bots of the configured group are observed, each tick's
    unsent enemies within relevancy tested on both sets, and its stop
    prints every episode, a line of them by the point that opened each, one
    by distance, length and end, and the real players' reveal timing, its
    always-sent samples left out given baseline false, and gives each set's
    rates, anti-ESP's frame cost, the harness's own and how many sent sets
    stood apart from the relay's, its lines headed by the name given. Each
    viewer's hold is seeded in its sink's first call. Totals pool across
    the seeds it is started for
--]]

function Reveals.probe(name: string?, baseline: boolean?): Probe
	-- Required here, so this module's pure parts load without the dev game, as its cases load them
	local Game: any = require(ServerScriptService.Server.Game)
	local Network = require(ReplicatedStorage.Shared.Network.Server)
	local RunService: RunService = game:GetService("RunService")

	local named: string = name or NAME
	local kept: boolean = baseline ~= false
	local server: Tread.Server, shared: Tread.Shared, settings: Tread.ServerSettings = Game.get()
	local near: number = settings.antiEsp.nearRadius
	local interval: number = 1 / shared.rates.relay

	local watches: { Watch } = {}
	local viewings: { [Key]: Viewing } = {} -- Each real player's timing, by its key
	local looking: Looking = {
		targets = {},
		blocked = Engine.occlusion(settings.antiEsp.include),
		enter = settings.relevancy.enter,
		found = {},
		body = Episodes.sighting(BODY_SET),
		hull = Episodes.sighting(HULL_SET),
		reason = AntiEsp.reason,
		isSent = Relay.isSent,
		timing = Ticks.timing(near, interval, kept),
		checked = 0,
		apart = 0,
	}

	local began: number = 0
	local cost: number = 0 -- Seconds the sinks took
	local ticks: number = 0 -- Relay ticks they ran on
	local lastTick: number? = nil
	local framedAt: number? = nil -- os.clock at the newest PreSimulation, nil before the window's first
	local framedShared: number = 0 -- GetServerTimeNow then
	local framing: RBXScriptConnection? = nil

	-- Pooled across the seeds
	local pooledFound: { Episode } = {}
	local pooledHours: number = 0

	-- A real player's report, heard inside Volt's receive loop, which counts a yield as a failure, so it never yields
	local function hear(
		key: Key,
		window: number,
		kind: string,
		slot: number,
		sent: number,
		arrived: number,
		drawn: number,
		waited: number,
		render: number,
		x: number,
		z: number
	)
		local received: number = Workspace:GetServerTimeNow()
		local viewing: Viewing? = viewings[key]
		if viewing == nil then
			return
		end

		-- Read only for a held slot, so the reason is asked about one of the slot table's slots
		local reason: string? = nil
		if kind == "Steady" and viewing.held[slot] ~= nil then
			reason = AntiEsp.reason(key, slot)
		end

		local report: Report = {
			window = window,
			kind = kind,
			slot = slot,
			sent = sent,
			arrived = arrived,
			drawn = drawn,
			waited = waited,
			render = render,
			x = x,
			z = z,
		}

		Draws.heard(looking.timing, viewing, report, received, reason)
	end

	-- Whether a real player still in has a reveal waiting for its report
	local function owed(): boolean
		for key: Key, viewing: Viewing in viewings do
			-- Only a real player's watch has a timing
			local player: Player = key :: Player
			if player.Parent ~= nil and next(viewing.pending) ~= nil then
				return true
			end
		end

		return false
	end

	local function watch(key: Key, viewerName: string, real: boolean, character: () -> Tread.Character?)
		local entry: Watch = Hold.watcher(key, viewerName, real, character, function (): { [string]: any }
			return Tread.decode(VERSION, "keyframe", server:keyframe(key))
		end)

		local viewing: Viewing? = entry.viewing
		if viewing then
			viewings[key] = viewing
		end

		-- Disconnected at stop, or by the taps when the viewer leaves
		entry.stop = server:observe(key, function (tick: number, data: buffer)
			local started: number = os.clock()
			if tick ~= lastTick then
				lastTick = tick
				ticks += 1
				looking.targets = server:getAll()

				-- The first sink of a relay tick runs just after the flush that sent its blocks, or with a round out on the
				-- workers after the finish's, a Heartbeat past the dispatch's flush that sent an in-process view's
				local at: number? = framedAt
				if at and next(viewings) ~= nil then
					Draws.stamp(looking.timing, tick, at, framedShared, started, Workspace:GetServerTimeNow())
				end
			end

			Hold.take(entry, Tread.decode(VERSION, "tap", data))
			Look.look(looking, entry, tick)
			cost += os.clock() - started
		end)

		table.insert(watches, entry)
	end

	local function start(entries: { any })
		table.clear(watches)
		table.clear(viewings)
		table.clear(looking.found)
		looking.checked = 0
		looking.apart = 0
		cost = 0
		ticks = 0
		lastTick = nil
		framedAt = nil
		began = os.clock()

		local timing: Timing = Ticks.timing(near, interval, kept)
		looking.timing = timing

		for _, player: Player in Players:GetPlayers() do
			if Game.characterOf(player) then
				timing.players += 1
				watch(player, player.Name, true, function (): Tread.Character?
					return Game.characterOf(player)
				end)
			end
		end

		local taken: number = 0
		for _, entry: any in entries do
			if taken >= VIEWERS then
				break
			elseif entry.group == GROUP then
				taken += 1

				local character: Tread.Character = entry.character
				watch(entry.volt, entry.volt.Name, false, function (): Tread.Character?
					return character
				end)
			end
		end

		-- A probe that never stopped holds the one listener the event takes, which this window takes over
		local listening: (() -> ())? = Listening
		if listening then
			listening()
		end

		local stamping: RBXScriptConnection? = framing
		if stamping then
			stamping:Disconnect()
		end

		Window = Window % WINDOWS + 1
		timing.window = Window

		-- Bound for the window, and each report queued since the last one carries a window number this drops
		Network.rate(EVENT, PER_SECOND, BURST)
		Listening = Network.revealDrawn.on(hear)
		framing = RunService.PreSimulation:Connect(function ()
			framedAt = os.clock()
			framedShared = Workspace:GetServerTimeNow()
		end)

		Workspace:SetAttribute(ATTRIBUTE, Window)
	end

	local function stop(samples: { [string]: { number } }): string
		for _, entry: Watch in watches do
			entry.stop()
		end

		local seconds: number = os.clock() - began
		local stamping: RBXScriptConnection? = framing
		if stamping then
			stamping:Disconnect()
			framing = nil
		end

		-- Each report owed leaves its client within its own wait of the window's close, so this waits its deadline at
		-- most, and the timing line counts each reveal whose report never came as unreported. The sinks are gone, so no
		-- tick is stamped after the last, and the line counts each report still waiting for one as past the ring
		Workspace:SetAttribute(ATTRIBUTE, nil)
		local deadline: number = os.clock() + WAIT
		while owed() and os.clock() < deadline do
			RunService.Heartbeat:Wait()
		end

		local listening: (() -> ())? = Listening
		if listening then
			listening()
			Listening = nil
		end

		local found: { Episode } = looking.found
		local real: number = 0
		for _, entry: Watch in watches do
			if entry.real then
				real += 1
			end
		end

		local viewerHours: number = #watches * seconds / SECONDS_PER_HOUR
		local realHours: number = real * seconds / SECONDS_PER_HOUR
		pooledHours += viewerHours

		for _, episode: Episode in found do
			print(Lines.describe(episode))
			table.insert(pooledFound, episode)
		end

		print(Lines.byPoint(found, named))
		print(Lines.ends(found, near, samples, named))
		print(TimingLine.timingLine(looking.timing, named))

		local p95s: { number } = samples.antiEspP95Ms or {}
		local worst: number = Frames.percentile(p95s, WORST)
		local frameCost: string =
			string.format("antiEsp p95 reads p95 %.3f ms, worst %.3f ms", Frames.percentile(p95s, P95), worst)
		local failOpens: string = `{sum(samples.antiEspFailOpens or {})} fail-opens`
		local harness: string =
			string.format("harness %.3f ms a relay tick", ticks > 0 and cost * MILLISECONDS / ticks or 0)

		local watched: string =
			string.format("%d viewers (%d real) over %.2f viewer-hours", #watches, real, viewerHours)

		local parts: { string } = {
			watched,
			Lines.counts(found, pooledFound, viewerHours, realHours, pooledHours),
			frameCost,
			failOpens,
			harness,
			`sent set {looking.apart} of {looking.checked} apart`,
		}

		return `{named}: {table.concat(parts, SEPARATOR)}`
	end

	return { start = start, stop = stop }
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Hold, _: Types.Look, _: Types.Episodes, _: Types.Markers, _: Types.Lines, _: Types.Ticks, _: Types.Draws, _: Types.TimingLine, _: Types.Openings =
	Reveals, Hold, Look, Episodes, Markers, Lines, Ticks, Draws, TimingLine, Openings
local _: typeof(Reveals), _: typeof(Hold), _: typeof(Look), _: typeof(Episodes), _: typeof(Markers), _: typeof(Lines), _: typeof(Ticks), _: typeof(Draws), _: typeof(TimingLine), _: typeof(Openings) =
	Reveals :: Types.Own,
	Hold :: Types.Hold,
	Look :: Types.Look,
	Episodes :: Types.Episodes,
	Markers :: Types.Markers,
	Lines :: Types.Lines,
	Ticks :: Types.Ticks,
	Draws :: Types.Draws,
	TimingLine :: Types.TimingLine,
	Openings :: Types.Openings

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Reveals, { Hold, Look, Episodes, Markers, Lines, Ticks, Draws, TimingLine, Openings }, "Reveals")

return Reveals :: Types.Reveals
