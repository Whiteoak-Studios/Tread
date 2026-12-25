--[[
    The run's lists of samples: a value pushed onto one, its spread at
    several shares with their labels, its sum, and Tread's time a Heartbeat
    split by the place it takes in its tick
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Common = require(script.Parent.Common)
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local Rings = require(script.Parent.Rings)
local Types = require(ServerScriptService.Server.Bots.Config.Types.Run)

local PERCENTILES: { number } = require(ServerScriptService.Server.Bots.Config).percentiles
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which stage times print in
local DEADLINE: number = MILLISECONDS * require(ServerScriptService.Server.Config.Limiter).frameSeconds
local PERCENT: number = 100 -- Turns a share into the number a pNN label shows
local SHARES: string = "/" -- Between one figure's percentiles, and between their labels
local PLACES: { string } = Common.PLACES

type Readout = Types.Readout
type Samples = Types.Samples

export type Cost = { mean: number, maximum: number, over: number, longest: number }

local Lists = {}

-- In frame order, before a percentile sorts the list. An unread stretch breaks any run of late frames.
function Lists.cost(times: { number }, gaps: { [number]: boolean }?): Cost
	local sum: number, maximum: number = 0, 0
	local over: number, longest: number, streak: number = 0, 0, 0
	for index: number, time: number in times do
		sum += time
		maximum = math.max(maximum, time)
		if gaps and gaps[index] then
			streak = 0
		end

		if time > DEADLINE then
			over += 1
			streak += 1
			longest = math.max(longest, streak)
		else
			streak = 0
		end
	end

	return { mean = sum / math.max(1, #times), maximum = maximum, over = over, longest = longest }
end

-- A list's percentiles in one figure, the configured ones unless shares are given, each in the format given. It sorts
-- the list in place
function Lists.spread(values: { number }, format: string, shares: { number }?): string
	local figures: { string } = {}
	for _, share: number in shares or PERCENTILES do
		table.insert(figures, string.format(format, Frames.percentile(values, share)))
	end

	return table.concat(figures, SHARES)
end

-- The pNN labels of a list of shares in one figure, as spread lays them out
function Lists.labels(shares: { number }): string
	local names: { string } = {}
	for _, share: number in shares do
		table.insert(names, `p{math.round(share * PERCENT)}`)
	end

	return table.concat(names, SHARES)
end

-- Puts a value at the end of a figure's samples, its list made at its first
function Lists.push(samples: Samples, name: string, value: number)
	local list: { number } = samples[name] or {}
	samples[name] = list
	table.insert(list, value)
end

-- A list's sum, 0 for none
function Lists.sum(values: { number }?): number
	local summed: number = 0
	for _, value: number in values or {} do
		summed += value
	end

	return summed
end

-- Tread's time less the bots' stage and the bots' stage's own in each Heartbeat, in milliseconds, a list a place
function Lists.byPlace(readout: Readout): ({ { number } }, { { number } })
	local tread: { { number } } = {}
	local bots: { { number } } = {}
	for place: number = 1, #PLACES do
		tread[place] = {}
		bots[place] = {}
	end

	for index: number, place: number in Rings.places(readout.flags) do
		if place > 0 then
			table.insert(tread[place], (readout.times[index] - readout.bots[index]) * MILLISECONDS)
			table.insert(bots[place], readout.bots[index] * MILLISECONDS)
		end
	end

	return tread, bots
end

return Lists
