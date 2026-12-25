--[[
    The run's readers of the tick loop's rings: the newest settled tick, the
    stages' times summed by tick and the finishes, each Heartbeat taken with
    the bots' stage, and the places, rounds and split its flags show
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tick = require(Packages.Tread.Server.Tick)

local Common = require(script.Parent.Common)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local TICK_STAGES: { string } = require(ServerScriptService.Server.Bots.Config).tick.stages
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local SUM: string = " + " -- Between the summed stages' names
local PLACES: { string } = Common.PLACES

-- What a sum reads of a ring of times, a stage's or the finishes'
type Timed = { times: { number }, ticks: { number }, held: number, head: number }

type Readout = Types.Readout

local Rings = {}

--[[
    The newest tick whose work is all done, its relay's finish included:
    the newest the tick loop ran, or the one before while that one is held
--]]

function Rings.settled(): number
	local ran: number = Tick.counts()
	if Tick.holding() then
		return ran - 1
	end

	return ran
end

-- Adds each time a ring holds onto the total of the tick it ran on, newest first, from newest back to the oldest
local function addTimes(totals: { number }, ring: Timed, oldest: number, newest: number)
	local size: number = #ring.times

	for back: number = 1, ring.held do
		local index: number = (ring.head - back) % size + 1
		local tick: number = ring.ticks[index]
		if tick < oldest then
			break
		elseif tick <= newest then
			totals[tick - oldest + 1] += ring.times[index]
		end
	end
end

--[[
    The configured tick stages' times summed tick by tick, oldest first, in
    seconds: the newest count ticks to the newest any of them ran on, or to
    through when given, at most the longest ring's length and none before
    the oldest their rings hold, each the time of every configured stage
    that ran on that tick and of the finish of a held one, given finishes.
    Any other stage is left out. A configured one missing is refused, and so
    is one whose ring is full and holds no tick as old as the window's
    oldest, since it may have run on a tick of the window it no longer holds
--]]

function Rings.tickTotals(stages: { Tick.Stage }, count: number, finishes: Tick.Ring?, through: number?): { number }
	local summed: { Tick.Stage } = {}
	local newest: number = 0
	local floor: number = math.huge -- The oldest tick any of their rings holds
	local length: number = 0

	for _, stage: Tick.Stage in stages do
		if table.find(TICK_STAGES, stage.name) then
			local size: number = #stage.times
			table.insert(summed, stage)
			length = math.max(length, size)

			if stage.held > 0 then
				newest = math.max(newest, stage.ticks[(stage.head - 1) % size + 1])
				floor = math.min(floor, stage.ticks[(stage.head - stage.held) % size + 1])
			end
		end
	end

	if #summed ~= #TICK_STAGES then
		error(`Run.tickTotals sums the stages {table.concat(TICK_STAGES, SUM)}, and the tick has {#summed} of them`, 2)
	end

	if through then
		newest = math.min(newest, through)
	end

	local oldest: number = math.max(newest - math.min(count, length) + 1, floor)
	local totals: { number } = table.create(math.max(newest - oldest + 1, 0), 0)

	for _, stage: Tick.Stage in summed do
		local size: number = #stage.times
		local first: number = stage.ticks[(stage.head - stage.held) % size + 1] -- The oldest tick its ring holds

		if stage.held == size and first > oldest then
			error(
				`Run.tickTotals sums ticks {oldest} to {newest}, and {stage.name}'s full ring holds none before {first}`,
				2
			)
		end

		addTimes(totals, stage, oldest, newest)
	end

	-- A finish is kept once a tick a time, so its ring, as long as the stages', always reaches the window's oldest
	if finishes then
		addTimes(totals, finishes, oldest, newest)
	end

	return totals
end

-- The finishes' times, in seconds, of the held ticks after one tick and up to another, newest first
function Rings.finishTimes(finishes: Tick.Ring, after: number, through: number): { number }
	local size: number = #finishes.times
	local times: { number } = {}

	for back: number = 1, finishes.held do
		local index: number = (finishes.head - back) % size + 1
		local tick: number = finishes.ticks[index]
		if tick <= after then
			break
		elseif tick <= through then
			table.insert(times, finishes.times[index])
		end
	end

	return times
end

--[[
    Takes each Heartbeat the tick loop's ring holds since the readout's
    newest into it, oldest first, with the time the bots' stage took in it
    from that stage's ring by the Heartbeat each run came in, and counts as
    lost any the ring no longer holds
--]]

function Rings.takeBeats(readout: Readout, beats: Tick.Heartbeats, bots: Tick.Stage?)
	local newest: number = beats.count
	local fresh: number = newest - readout.through
	local taken: number = math.min(fresh, beats.held)
	if fresh > taken then
		readout.lost += fresh - taken
		local gaps: { [number]: boolean } = readout.gaps or {}
		gaps[#readout.times + 1] = true
		readout.gaps = gaps
	end

	local inBeat: { [number]: number } = {}
	if bots then
		local size: number = #bots.times
		for back: number = 1, bots.held do
			local index: number = (bots.head - back) % size + 1
			local beat: number = bots.beats[index]
			if beat <= readout.through then
				break
			end

			inBeat[beat] = (inBeat[beat] or 0) + bots.times[index]
		end
	end

	local size: number = #beats.times
	for beat: number = newest - taken + 1, newest do
		local index: number = (beats.head - (newest - beat) - 1) % size + 1
		table.insert(readout.times, beats.times[index])
		table.insert(readout.flags, beats.flags[index])
		table.insert(readout.bots, inBeat[beat] or 0)
	end

	readout.through = newest
end

-- Tread's time less the bots' stage in every Heartbeat a readout took, oldest first, in milliseconds
function Rings.pooled(readout: Readout): { number }
	local times: { number } = table.create(#readout.times, 0)
	for index: number, time: number in readout.times do
		times[index] = (time - readout.bots[index]) * MILLISECONDS
	end

	return times
end

--[[
    Each Heartbeat's place in its tick, oldest first: 1 for one a tick began
    in, 2 for the next, 3 for the one after, the last place for any later,
    and 0 for one before the first a tick began in
--]]

function Rings.places(flags: { number }): { number }
	local places: { number } = table.create(#flags, 0)
	local place: number = 0

	for index: number, flag: number in flags do
		if bit32.btest(flag, Tick.TICKED) then
			place = 1
		elseif place > 0 then
			place = math.min(place + 1, #PLACES)
		end

		places[index] = place
	end

	return places
end

-- Whether the tick loop's Heartbeat of that count began a tick, false for one its ring holds no longer or not yet
function Rings.ticked(beats: Tick.Heartbeats, count: number): boolean
	if count < 1 or count > beats.count or count <= beats.count - beats.held then
		return false
	end

	return bit32.btest(beats.flags[(count - 1) % #beats.flags + 1], Tick.TICKED)
end

--[[
    The relay's rounds over a window's Heartbeats, one for each Heartbeat a
    round went out in, held as it ended: one a tick began in, or one a
    deferred tick's rest ran in. How many the next Heartbeat's poll
    released, and how many it didn't. The newest, with no Heartbeat after
    it, counts as neither
--]]

function Rings.rounds(flags: { number }): (number, number)
	local dispatching: number = bit32.bor(Tick.TICKED, Tick.DEFERRED)
	local inTime: number, late: number = 0, 0

	for index: number = 1, #flags - 1 do
		local flag: number = flags[index]
		if bit32.btest(flag, Tick.HELD) and bit32.btest(flag, dispatching) then
			if bit32.btest(flags[index + 1], Tick.RELEASED) then
				inTime += 1
			else
				late += 1
			end
		end
	end

	return inTime, late
end

--[[
    The split by stage over a window's Heartbeats: the ticks deferred, one
    for each Heartbeat a deferred tick's rest ran in, and the fallbacks, each
    a tick run whole right after one that deferred. A tick deferred when the
    Heartbeat after it ran a rest, so the newest, with none after it, is
    neither deferred nor whole
--]]

function Rings.deferrals(flags: { number }): (number, number)
	local deferred: number, fallbacks: number = 0, 0
	local before: boolean = false -- Whether the tick before deferred

	for index: number, flag: number in flags do
		if bit32.btest(flag, Tick.DEFERRED) then
			deferred += 1
		end

		local after: number? = flags[index + 1]
		if after and bit32.btest(flag, Tick.TICKED) then
			local defers: boolean = bit32.btest(after, Tick.DEFERRED)
			if before and not defers then
				fallbacks += 1
			end

			before = defers
		end
	end

	return deferred, fallbacks
end

return Rings
