--[[
    The Wiring scenario's anti-ESP check: a target behind an occluder kept
    from its viewer and sent once the occluder goes, then again with verdict
    memory on, each answer served from it until a listener hears a change
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local AntiEsp = require(Packages.Tread.Server.AntiEsp)

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local CityOccluders = require(ServerScriptService.Server.Functions.CityOccluders)
local WaitFor = require(ServerScriptService.Server.Functions.WaitFor)

local OCCLUDER_SIZE: Vector3 = require(ServerScriptService.Server.Config.Wiring).occluder
local ASIDE: Vector3 = require(ServerScriptService.Server.Config.Wiring).aside
local SECONDS: number = require(ServerScriptService.Server.Config.Wiring).seconds
local SETTLE: number = require(ServerScriptService.Server.Config.Wiring).settle

-- The dev game's own anti-ESP hold and visible rate, which set how long an answer cast afresh takes to hide a visible
-- pair whose line is blocked
local HOLD: number = require(ServerScriptService.Server.Config.Tread).antiEsp.hold
local VISIBLE_RATE: number = require(ServerScriptService.Server.Config.Tread).antiEsp.visibleRate
local RECHECKS: number = require(ServerScriptService.Server.Config.Wiring).rechecks

-- Seconds the target must stay sent once the moved occluder blocks its line, past when a fresh answer would have hidden
-- it, so only an answer served from memory keeps it sent
local SERVED: number = HOLD + RECHECKS / VISIBLE_RATE

-- The dev game's simulation and relay rates, which set how soon an answer cast afresh reveals a near hidden pair whose
-- line is clear: at its next near recheck, the next server tick, then the next relay run
local SIMULATION_RATE: number = require(ReplicatedStorage.Shared.Dev.Config).rates.simulation
local RELAY_RATE: number = require(ReplicatedStorage.Shared.Dev.Config).rates.relay
local REVEALS: number = require(ServerScriptService.Server.Config.Wiring).reveals

-- Seconds the target must stay unsent once nothing stands on its line, past when a fresh answer would have revealed
-- it, so only an answer or box served from memory keeps it hidden
local KEPT_HIDDEN: number = REVEALS * (1 / SIMULATION_RATE + 1 / RELAY_RATE)

-- What the check writes into the run's record for its clean-up: each occluder it places, and verdict memory as the run
-- found it while the check has it on
type Made = {
	parts: { Instance },
	memory: boolean?,
}

local VerdictMemory = {}

--[[
    Waits until verdict memory has kept answers past where its count stood
    and SETTLE seconds have gone, long enough for every pair's recheck to
    keep its own, up to SECONDS, and gives whether it got there
--]]

local function keptPast(stood: number): boolean
	local settled: number = os.clock() + SETTLE

	return WaitFor(SECONDS, function (): boolean
		local kept: number = AntiEsp.memory()

		return kept > stood and os.clock() >= settled
	end)
end

--[[
    Whether holds says so at every Heartbeat for seconds, the wait held to
    that deadline, giving false at the first Heartbeat it doesn't
--]]

local function heldFor(seconds: number, holds: () -> boolean): boolean
	local deadline: number = os.clock() + seconds

	while os.clock() < deadline do
		if not holds() then
			return false
		end

		RunService.Heartbeat:Wait()
	end

	return holds()
end

--[[
    Anti-ESP's player pairs failed open on the server since start, a read
    that changes nothing
--]]

local function failOpens(): number
	local _, _, failed: number = AntiEsp.counts()

	return failed
end

--[[
    An occluder placed at a point in the city block's occluder folder, which
    the dev game's anti-ESP casts against, erroring when the place has none
--]]

local function place(name: string, at: Vector3): Part
	local canCollide: boolean = false -- Only anti-ESP's rays meet it
	local canQuery: boolean = true
	local folder: Instance? = CityOccluders()
	if not folder then
		error("Workspace.TestContent.CityBlock.Occluders is missing, so no occluder this places would count")
	end

	return Anchored(name, OCCLUDER_SIZE, CFrame.new(at), canCollide, canQuery, folder)
end

VerdictMemory.place = place

--[[
    Checks the target behind the occluder is not sent to the viewer and is
    once the occluder goes, then again with verdict memory on, along the
    line between them. Gives whether it was hidden and then shown, and the
    report's account of the memory checks
--]]

function VerdictMemory.check(
	sent: () -> boolean,
	occluder: Part,
	line: Vector3,
	made: Made,
	problems: { string }
): (boolean, boolean, string)
	local hidden: boolean = not sent()
	if not hidden then
		table.insert(problems, "the target behind the occluder was sent to the viewer")
	end

	occluder:Destroy()
	local shown: boolean = WaitFor(SECONDS, sent)

	if not shown then
		table.insert(problems, `with the occluder gone the target was not sent to the viewer within {SECONDS} s`)
	end

	-- And again with verdict memory on. A second occluder waits off the line, placed while memory is off so its
	-- arrival moves no epoch. Each change to the include list waits first for answers kept past where the count
	-- stood, so the pair's kept answer goes only through the listener that hears the change
	local moved: Part = place("WiringMovedOccluder", line + ASIDE)
	table.insert(made.parts, moved)

	local remembered: boolean = AntiEsp.memoryOn()
	local remember: boolean = true
	made.memory = remembered
	AntiEsp.useMemory(remember)
	local startKept: number, startBoxRays: number = AntiEsp.memory()

	if not keptPast(startKept) then
		table.insert(
			problems,
			`with verdict memory on no answer was kept within {SECONDS} s, so DescendantAdded is unproven`
		)
	end

	-- Onto the line by CFrame, which no listener hears, so the target stays sent only while this pair's own answer
	-- is served from memory, as the listener's check below needs it to be. A fail-open would keep it sent too
	local failedBefore: number = failOpens()
	moved.CFrame = CFrame.new(line)
	local served: boolean = heldFor(SERVED, sent)

	local failed: number = failOpens() - failedBefore
	if not served then
		local unproven: string = "so its answer was cast afresh and DescendantAdded is unproven"
		table.insert(problems, `the target was hidden within {SERVED} s of an occluder moved onto its line, {unproven}`)
	end

	if failed > 0 then
		local unproven: string = "so the target may have been sent without memory and DescendantAdded is unproven"
		table.insert(
			problems,
			`anti-ESP failed open {failed} times on the server while the target was held sent, {unproven}`
		)
	end

	local again: Part = place("WiringMemoryOccluder", line)
	table.insert(made.parts, again)

	local rehidden: boolean = WaitFor(SECONDS, function (): boolean
		return not sent()
	end)

	if not rehidden then
		table.insert(problems, `with verdict memory on the target was still sent behind an occluder after {SECONDS} s`)
	end

	local hiddenKept: number = AntiEsp.memory()
	if not keptPast(hiddenKept) then
		local unproven: string = "so DescendantRemoving is unproven"
		table.insert(problems, `with the target hidden no answer was kept within {SECONDS} s, {unproven}`)
	end

	-- Both off the line by CFrame, unheard, so the target stays unsent only while this pair's hidden answer or kept
	-- box is served from memory, as the listener's check below needs it to be
	moved.CFrame = CFrame.new(line + ASIDE)
	again.CFrame = CFrame.new(line + ASIDE)
	local stayed: boolean = heldFor(KEPT_HIDDEN, function (): boolean
		return not sent()
	end)

	if not stayed then
		local within: string = string.format("%.2f", KEPT_HIDDEN)
		local unproven: string = "so its answer was cast afresh and DescendantRemoving is unproven"
		table.insert(
			problems,
			`the target was sent within {within} s of both occluders moving off its line, {unproven}`
		)
	end

	-- Gone from the include list, which the listener hears, so the pair is cast afresh against a clear line
	again:Destroy()
	local reshown: boolean = WaitFor(SECONDS, sent)

	if not reshown then
		table.insert(
			problems,
			`with verdict memory on the target was not sent within {SECONDS} s of the occluder going`
		)
	end

	local endKept: number, endBoxRays: number = AntiEsp.memory()
	local kept: number, boxRays: number = endKept - startKept, endBoxRays - startBoxRays
	AntiEsp.useMemory(remembered)
	made.memory = nil

	local checks: string = `served {served}, hidden {rehidden}, kept hidden {stayed} and shown {reshown}`
	local memory: string = `with memory {checks}, {kept} kept answers and {boxRays} box rays`

	return hidden, shown, memory
end

return VerdictMemory
