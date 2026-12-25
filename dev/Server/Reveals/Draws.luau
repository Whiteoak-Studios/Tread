--[[
    The real players' reports of their draws, heard into the reveal timing
    and met with its ring, and each relay tick stamped into that ring once
    the reports waiting for it are met
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Sequence = require(Packages.Tread.Codec.Sequence)

local Common = require(script.Parent.Common)
local Ticks = require(script.Parent.Ticks)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local SLOT_IDS: number = Common.SLOT_IDS
local MILLISECONDS: number = Common.MILLISECONDS
local NO_TICK: number = Common.NO_TICK

type Report = Types.Report
type Reveal = Types.Reveal
type Stamp = Types.Stamp
type Timed = Types.Timed
type Timing = Types.Timing
type Viewing = Types.Viewing
type Waiting = Types.Waiting

local Draws = {}

-- Whether a server time is at or past the ring's newest tick, so no tick it holds yet has one after it
local function pastNewest(timing: Timing, shared: number): boolean
	local newest: Stamp? = Common.stampOf(timing.ring, timing.newest)
	if timing.newest == NO_TICK or newest == nil then
		return true
	end

	return shared >= newest.shared
end

--[[
    Meets a Drawn report's reveal with the ring at its draw, unless the draw
    is at or past the newest tick, and gives whether it did: the server's
    root lerped there, or past the ring when no ticks it holds bracket it
--]]

local function meetDraw(timing: Timing, reveal: Reveal): boolean
	if pastNewest(timing, reveal.drawn) then
		return false
	end

	local held: boolean, x: number, z: number = Ticks.atShared(timing.ring, reveal.id, reveal.drawn)
	if held then
		reveal.drawX = x
		reveal.drawZ = z
	else
		timing.past += 1
	end

	return true
end

--[[
    Meets a Steady sample with the ring at its render time and its draw,
    unless either is at or past the newest tick, and gives whether it did:
    kept, near or far by its pair's newest tick, or past the ring when no
    ticks it holds bracket both
--]]

local function meetSample(timing: Timing, viewing: Viewing, report: Report, id: number): boolean
	if pastNewest(timing, report.drawn) or Sequence.difference(math.floor(report.render), timing.newest) >= 0 then
		return false
	end

	local rendered: boolean, shared: number, renderX: number, renderZ: number =
		Ticks.atRender(timing, id, report.render)
	local held: boolean, drawX: number, drawZ: number = Ticks.atShared(timing.ring, id, report.drawn)
	if not rendered or not held then
		timing.past += 1
		return true
	end

	local timed: Timed? = viewing.pairs[id]
	table.insert(timing.samples, {
		near = timed ~= nil and timed.distance <= timing.near,
		lag = (report.drawn - shared) * MILLISECONDS,
		fromRender = Common.across(report.x, report.z, renderX, renderZ),
		atDraw = Common.across(report.x, report.z, drawX, drawZ),
	})

	return true
end

-- Meets each waiting report the ring now holds a tick after, and keeps the rest waiting in the order heard
local function settle(timing: Timing)
	local waiting: { Waiting } = timing.waiting
	local index: number = 1
	while index <= #waiting do
		local entry: Waiting = waiting[index]
		local reveal: Reveal? = entry.reveal
		local met: boolean = false
		if reveal then
			met = meetDraw(timing, reveal)
		else
			met = meetSample(timing, entry.viewing, entry.report, entry.id)
		end

		if met then
			table.remove(waiting, index)
		else
			index += 1
		end
	end
end

--[[
    Stamps a relay tick into the ring over its oldest entry, with the clocks
    at the PreSimulation of the frame that ran it and at its first sink, its
    roots cleared for the tick's looks to fill, and gives the entry. Each
    waiting report is met first, while the newest tick's roots are all in
--]]

function Draws.stamp(
	timing: Timing,
	tick: number,
	at: number,
	shared: number,
	sentAt: number,
	sentShared: number
): Stamp
	settle(timing)

	local stamp: Stamp = timing.ring[tick % #timing.ring + 1]
	stamp.tick = tick
	stamp.at = at
	stamp.shared = shared
	stamp.sentAt = sentAt
	stamp.sentShared = sentShared
	table.clear(stamp.x)
	table.clear(stamp.z)
	timing.newest = tick

	return stamp
end

--[[
    A Steady report sampled against the ring, or waiting for a tick after
    it, unless the baseline is left out, its slot isn't held or it is a
    teammate
--]]

local function sample(timing: Timing, viewing: Viewing, report: Report, reason: string?)
	local generation: number? = viewing.held[report.slot]
	if not timing.baseline or generation == nil or reason == "Teammate" then
		return
	end

	local id: number = report.slot + generation * SLOT_IDS
	if not meetSample(timing, viewing, report, id) then
		table.insert(timing.waiting, { reveal = nil, viewing = viewing, report = report, id = id })
	end
end

--[[
    Hears a real player's report into the window's timing. One of another
    window is dropped; each other bounds the clock offset from below by its
    send against its arrival; a Drawn or Undrawn one closes its slot's
    reveal waiting and bounds the offset from above by that reveal's trip,
    a Drawn one also met with the ring at its draw; and a Steady one is
    sampled against the ring. A draw or render time at or past the ring's
    newest tick waits for a later tick's stamp

    @ received | the server's GetServerTimeNow as the report is heard
    @ reason | anti-ESP's reason for the slot, read for a Steady report of a held slot
--]]

function Draws.heard(timing: Timing, viewing: Viewing, report: Report, received: number, reason: string?)
	if report.window ~= timing.window then
		return
	end

	timing.lo = math.max(timing.lo, report.sent - received)
	timing.ups += 1

	if report.kind == "Steady" then
		sample(timing, viewing, report, reason)
		return
	end

	local reveal: Reveal? = viewing.pending[report.slot]
	if reveal == nil then
		return
	end

	viewing.pending[report.slot] = nil
	reveal.report = report.kind
	reveal.arrived = report.arrived
	reveal.drawn = report.drawn
	reveal.waited = report.waited
	reveal.render = report.render
	reveal.x = report.x
	reveal.z = report.z

	timing.hi = math.min(timing.hi, report.arrived - reveal.sentShared)
	timing.downs += 1

	if report.kind == "Drawn" and not meetDraw(timing, reveal) then
		table.insert(timing.waiting, { reveal = reveal, viewing = viewing, report = report, id = reveal.id })
	end
end

return Draws
