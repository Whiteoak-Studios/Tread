--[[
    The reveal timing's ring of relay ticks and each real player's pairs
    timed on them: a window's timing, a pair's reveals and sightings tick
    by tick, and a character's root on the ring at a time
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Math = require(Packages.Tread.Step.Math)
local Sequence = require(Packages.Tread.Codec.Sequence)

local Common = require(script.Parent.Common)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local TimingConfig = require(ServerScriptService.Server.Config.Reveals).timing

local AHEAD: number = TimingConfig.ahead
local RING: number = TimingConfig.ring
local NO_TICK: number = Common.NO_TICK

type Held = Types.Held
type Reveal = Types.Reveal
type Stamp = Types.Stamp
type Timed = Types.Timed
type Timing = Types.Timing
type Viewing = Types.Viewing

local Ticks = {}

-- A character's root across the ground lerped a share of the way between two ticks, and whether both held it
local function rootAt(from: Stamp, to: Stamp, id: number, share: number): (boolean, number, number)
	local fromX: number?, fromZ: number? = from.x[id], from.z[id]
	local toX: number?, toZ: number? = to.x[id], to.z[id]
	if fromX == nil or fromZ == nil or toX == nil or toZ == nil then
		return false, 0, 0
	end

	return true, Math.lerp(fromX, toX, share), Math.lerp(fromZ, toZ, share)
end

--[[
    A window's reveal timing before its first tick, its ring made at its
    full size: near reveals and samples within near studs, a relay tick
    interval seconds long, and the always-sent samples kept given baseline
--]]

function Ticks.timing(near: number, interval: number, baseline: boolean): Timing
	local ring: { Stamp } = {}
	for index: number = 1, RING do
		ring[index] = { tick = NO_TICK, at = 0, shared = 0, sentAt = 0, sentShared = 0, x = {}, z = {} }
	end

	return {
		window = 0,
		players = 0,
		near = near,
		interval = interval,
		baseline = baseline,
		ring = ring,
		newest = NO_TICK,
		reveals = {},
		samples = {},
		lo = -math.huge,
		ups = 0,
		hi = math.huge,
		downs = 0,
		past = 0,
		waiting = {},
	}
end

-- A real player's timing before its first tick, over the hold its watch keeps
function Ticks.viewing(held: Held): Viewing
	return { held = held, pairs = {}, pending = {} }
end

--[[
    Whether a sent tick of a real player's pair takes the timing's own body
    test: the tick of its reveal, with no run of visible ticks before it,
    or a later sent tick while that reveal still seeks the target
--]]

function Ticks.seeks(viewing: Viewing, id: number, sent: boolean): boolean
	local timed: Timed? = viewing.pairs[id]
	if not sent or timed == nil then
		return false
	elseif timed.sent == false then
		return timed.since == nil
	end

	return timed.reveal ~= nil
end

-- A pair's timing before its first tick
local function timedPair(): Timed
	return {
		sent = nil,
		distance = 0,
		since = nil,
		sinceAt = 0,
		sinceShared = 0,
		sinceX = 0,
		sinceZ = 0,
		cleared = nil,
		clearedAt = 0,
		clearedReason = "",
		reveal = nil,
	}
end

-- Marks a reveal seen on a tick, with that tick's frame's clocks and the target's root across the ground on it
local function sawAt(reveal: Reveal, tick: number, at: number, shared: number, x: number, z: number)
	reveal.seen = tick
	reveal.seenAt = at
	reveal.seenShared = shared
	reveal.seenX = x
	reveal.seenZ = z
	reveal.seeking = 0
end

--[[
    A reveal on a stamped tick: seen at the start of the pair's open run of
    visible ticks before it, or on its own tick when the test there found
    the target, or else seeking it, and waiting on its slot for the report
    in place of any older reveal of the slot, which stays unreported
--]]

local function revealed(
	timing: Timing,
	viewing: Viewing,
	timed: Timed,
	stamp: Stamp,
	slot: number,
	id: number,
	visible: boolean,
	reason: string,
	x: number,
	z: number
)
	local cleared: number? = timed.cleared
	local reveal: Reveal = {
		slot = slot,
		id = id,
		tick = stamp.tick,
		sentAt = stamp.sentAt,
		sentShared = stamp.sentShared,
		distance = timed.distance,
		cleared = cleared or stamp.tick,
		clearedAt = cleared and timed.clearedAt or stamp.at,
		reason = cleared and timed.clearedReason or reason,
		seen = nil,
		seenAt = 0,
		seenShared = 0,
		seenX = 0,
		seenZ = 0,
		seeking = 0,
		report = nil,
		arrived = 0,
		drawn = 0,
		waited = 0,
		render = 0,
		x = 0,
		z = 0,
		drawX = nil,
		drawZ = nil,
	}

	local since: number? = timed.since
	if since then
		sawAt(reveal, since, timed.sinceAt, timed.sinceShared, timed.sinceX, timed.sinceZ)
	elseif visible then
		sawAt(reveal, stamp.tick, stamp.at, stamp.shared, x, z)
	else
		reveal.seeking = AHEAD
		timed.reveal = reveal
	end

	timed.since = nil
	viewing.pending[slot] = reveal
	table.insert(timing.reveals, reveal)
end

--[[
    Times one stamped relay tick of a real player's pair with a target's
    life, given anti-ESP's reason on it and whether the target was visible:
    the exact test's verdict on an unsent tick, the timing's own on a tick
    Reveals.seeks gave true for, and false on any other. An unsent tick
    after a sent one is a hide, ending the seeking of the pair's reveal, a
    sent tick after an unsent one a reveal, and each later sent tick tests
    on for that reveal until it is seen or ahead of them have passed

    @ x, z | the target's root across the ground on the tick
    @ distance | studs root to root on the tick
--]]

function Ticks.timeTick(
	timing: Timing,
	viewing: Viewing,
	stamp: Stamp,
	slot: number,
	id: number,
	sent: boolean,
	visible: boolean,
	reason: string,
	x: number,
	z: number,
	distance: number
)
	local timed: Timed = viewing.pairs[id] or timedPair()
	viewing.pairs[id] = timed
	timed.distance = distance

	local tick: number = stamp.tick
	if reason == "Hidden" or reason == "Untested" then
		timed.cleared = nil
	elseif timed.cleared == nil and (reason == "Clear" or reason == "FailOpen") then
		timed.cleared = tick
		timed.clearedAt = stamp.at
		timed.clearedReason = reason
	end

	local was: boolean? = timed.sent
	timed.sent = sent

	local seeking: Reveal? = timed.reveal
	if not sent then
		-- A hide ends its reveal's seeking, so no later sighting is taken for it
		if seeking then
			seeking.seeking = 0
			timed.reveal = nil
		end

		if not visible then
			timed.since = nil
		elseif timed.since == nil then
			timed.since = tick
			timed.sinceAt = stamp.at
			timed.sinceShared = stamp.shared
			timed.sinceX = x
			timed.sinceZ = z
		end
	elseif was == false then
		revealed(timing, viewing, timed, stamp, slot, id, visible, reason, x, z)
	elseif seeking and visible then
		sawAt(seeking, tick, stamp.at, stamp.shared, x, z)
		timed.reveal = nil
	elseif seeking then
		seeking.seeking -= 1
		if seeking.seeking == 0 then
			timed.reveal = nil
		end
	end
end

--[[
    A character's root across the ground at a server time, lerped between
    the two ticks in a row of the ring whose frames' clocks hold it, and
    whether the ring held it, which it doesn't past its ends
--]]

function Ticks.atShared(ring: { Stamp }, id: number, shared: number): (boolean, number, number)
	for _, from: Stamp in ring do
		local to: Stamp? = Common.stampOf(ring, from.tick + 1)
		if from.tick ~= NO_TICK and to and from.shared <= shared and shared < to.shared then
			return rootAt(from, to, id, (shared - from.shared) / (to.shared - from.shared))
		end
	end

	return false, 0, 0
end

--[[
    The server's clock and a character's root across the ground at a render
    time, in relay ticks by the low 16 bits a block carries, met with the
    ring's newest tick across the wrap and lerped between its whole tick and
    the next, and whether the ring held both
--]]

function Ticks.atRender(timing: Timing, id: number, render: number): (boolean, number, number, number)
	local whole: number = math.floor(render)
	local tick: number = timing.newest + Sequence.difference(whole, timing.newest)
	local from: Stamp? = Common.stampOf(timing.ring, tick)
	local to: Stamp? = Common.stampOf(timing.ring, tick + 1)
	if from == nil or to == nil then
		return false, 0, 0, 0
	end

	local share: number = render - whole
	local held: boolean, x: number, z: number = rootAt(from, to, id, share)

	return held, Math.lerp(from.shared, to.shared, share), x, z
end

return Ticks
