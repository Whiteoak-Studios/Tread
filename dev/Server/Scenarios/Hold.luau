--[[
    Calibrates the dev server's frame limiter at 60 Hz: with a player in,
    reads eight windows, plain and under spins of its own, with Tread's tick
    read once a frame, publishes each and judges the readings by its checks
--]]

--!strict
--!nolint DeprecatedApi
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Tick = require(ReplicatedStorage.Packages.Tread.Server.Tick)

local Hold = require(ServerScriptService.Server.Hold)
local Limiter = require(ServerScriptService.Server.Limiter)

local JOIN: number = require(ServerScriptService.Server.Config.Hold).join
local POLL: number = require(ServerScriptService.Server.Config.Hold).poll
local SETTLE: number = require(ServerScriptService.Server.Config.Hold).settle
local WINDOW: number = require(ServerScriptService.Server.Config.Hold).window
local GAP: number = require(ServerScriptService.Server.Config.Hold).gap
local GAPS: number = require(ServerScriptService.Server.Config.Hold).gaps
local WINDOWS: { Row } = require(ServerScriptService.Server.Config.Hold).windows
local EXTRA_MS: number = require(ServerScriptService.Server.Config.Hold).mixed.extraMs
local EVERY: number = require(ServerScriptService.Server.Config.Hold).mixed.every
local CHECKS: Hold.Checks = require(ServerScriptService.Server.Config.Hold).checks
local FOLDER: string = require(ServerScriptService.Server.Config.Limiter).folder
local MILLISECONDS_PER_SECOND: number = require(ReplicatedStorage.Shared.Dev.Frames).MILLISECONDS
local NAME: string = "Hold" -- What each window is named and published under, before its place in the run
local MIXED: string = "mixed" -- The kind of window spinning extra every so many Heartbeats

-- One window as the settings list it
type Row = { kind: string, spinMs: number }

-- What a run has running that its cleanup ends, whatever the run did
type Made = {
	reading: RBXScriptConnection?, -- The read of Tread's tick at PreAnimation, for the whole run
	spinning: RBXScriptConnection?, -- The open window's spin at Heartbeat
	window: Limiter.Window?, -- The limiter's window open
	counter: Hold.Counter?, -- And its tick counter, which the read feeds
}

--[[
    Spins the thread for that many ms by os.clock()
--]]

local function spinFor(spinMs: number)
	local ends: number = os.clock() + spinMs / MILLISECONDS_PER_SECOND
	repeat
		local spinning: number = os.clock()
	until spinning >= ends
end

--[[
    A window's spin as a Heartbeat handler of the scenario's own: its spin
    every Heartbeat, and in the mixed window the extra on top every so
    many, each such frame marked spun. A window with no spin gets none
--]]

local function spin(row: Row): RBXScriptConnection?
	local mixed: boolean = row.kind == MIXED
	if row.spinMs <= 0 and not mixed then
		return nil
	end

	local heartbeats: number = 0

	return RunService.Heartbeat:Connect(function ()
		heartbeats += 1

		if mixed and heartbeats % EVERY == 0 then
			Limiter.mark()
			spinFor(row.spinMs + EXTRA_MS)
		else
			spinFor(row.spinMs)
		end
	end)
end

--[[
    Waits for a player, a look every POLL seconds until JOIN seconds pass,
    and gives whether one joined
--]]

local function joined(): boolean
	local deadline: number = os.clock() + JOIN

	while #Players:GetPlayers() == 0 do
		if os.clock() >= deadline then
			return false
		end

		task.wait(POLL)
	end

	return true
end

--[[
    Reads one window: the limiter's window opened by hand with its tick
    counter and its spin, held open for WINDOW seconds, then closed, its
    figures printed and published as JSON under the limiter's folder
--]]

local function measure(made: Made, folder: Instance, index: number, row: Row): Hold.Window
	local name: string = `{NAME} {index}`
	local counter: Hold.Counter = Hold.counter(GAPS)
	local window: Limiter.Window = Limiter.open(name)

	made.window = window
	made.counter = counter
	made.spinning = spin(row)

	task.wait(WINDOW)

	-- The spin is disconnected here as its window closes, or by the run's cleanup when the run throws first
	local spinning: RBXScriptConnection? = made.spinning
	made.spinning = nil
	if spinning then
		spinning:Disconnect()
	end

	made.counter = nil
	made.window = nil

	local summary: Limiter.Summary = Limiter.close(window)
	local ticks: Hold.Ticks = Hold.ticks(counter)

	-- Selene's standard library has no version(), Roblox's global for the build it runs
	-- selene: allow(undefined_variable)
	local build: string = version()

	local value: StringValue = Instance.new("StringValue")
	value.Name = name
	value.Value = HttpService:JSONEncode({
		kind = row.kind,
		spinMs = row.spinMs,
		summary = summary,
		ticks = ticks,
		version = build,
	})
	value.Parent = folder

	print(`{name}, {row.kind} spinning {row.spinMs} ms, on Roblox {build}`)
	print(Limiter.line(summary))
	print(`{name} ticks: {Hold.line(ticks)}`)

	return { kind = row.kind, spinMs = row.spinMs, summary = summary, ticks = ticks }
end

--[[
    The run: Tread's tick read once a frame from here on, a player waited
    for, the settle, then each window in the settings' order with the gap
    between them, and the judge's verdict over them
--]]

local function drive(made: Made, folder: Instance): (boolean, string)
	-- At PreAnimation, after the last frame's Heartbeat work, so a read never lands between Tread's tick and another
	-- handler. The run's cleanup disconnects it
	made.reading = RunService.PreAnimation:Connect(function ()
		local counter: Hold.Counter? = made.counter
		if counter then
			local ran: number, dropped: number = Tick.counts()
			Hold.read(counter, ran, dropped, os.clock())
		end
	end)

	if not joined() then
		return false, `no player joined within {JOIN} s`
	end

	task.wait(SETTLE)

	local windows: { Hold.Window } = {}
	for index: number, row: Row in WINDOWS do
		if index > 1 then
			task.wait(GAP)
		end

		table.insert(windows, measure(made, folder, index, row))
	end

	return Hold.judge(windows, CHECKS)
end

return function (): (boolean, string | nil)
	if not Limiter.on() then
		return false, "the hold is off, and it runs only in a test whose args carry limiter = true"
	end

	local folder: Instance? = ServerStorage:FindFirstChild(FOLDER)
	if not folder then
		return false, `ServerStorage.{FOLDER} is missing, so no window could be published`
	end

	local made: Made = { reading = nil, spinning = nil, window = nil, counter = nil }
	local ran: boolean, passed: any, line: any = pcall(drive, made, folder)

	-- Every connection is disconnected here on every path, a throw included, so no spin or read outlives the run
	local spinning: RBXScriptConnection? = made.spinning
	if spinning then
		spinning:Disconnect()
	end

	local reading: RBXScriptConnection? = made.reading
	if reading then
		reading:Disconnect()
	end

	-- A window a throw left open is closed, so the limiter stops counting it
	local window: Limiter.Window? = made.window
	if window then
		Limiter.close(window)
	end

	if not ran then
		return false, `the run threw: {passed}`
	end

	print(`{NAME}: {line}`)

	return passed, line
end
