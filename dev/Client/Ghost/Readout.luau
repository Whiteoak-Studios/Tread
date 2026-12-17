--[[
    The ghosts' readout: each reading and the means taken of it, the lines
    its label shows, that label made in code, and a touch screen's button
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

-- Requiring it finds the module Tread's client already started, as the hitboxes do
local Interpolate = require(Packages.Tread.Client.Interpolate)

local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local GhostConfig = require(script.Parent.Parent.Config).ghost

local BUTTON: UDim2 = GhostConfig.button
local STILL: number = GhostConfig.still
local DRAWN: string = GhostConfig.drawn
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which every time the readout shows is in
local ONE_WAY: number = 0.5 -- The share of the network ping, a round trip, that a message spends on its way down
local BUTTON_ORDER: number = 1 -- The touch button's screen, drawn over the panels' wherever they meet, as theirs are
local TIME_FIGURE: string = "%.1f" -- Milliseconds and studs a second, as the readout shows them
local STUDS_FIGURE: string = "%.2f" -- Studs
local NO_LABEL: string = "no message yet" -- The server's state before its first message names one
local REST: string = "Rest (the server's send delay and a frame)" -- What the lag leaves past the delay and half the ping

-- A figure's newest reading, and the sum and count its mean is taken from
export type Figure = {
	last: number,
	sum: number,
	count: number,
}

-- What the readout shows, every mean counted since the switch went on or the server's label last changed
export type Readings = {
	label: string, -- The server's state its newest message named, empty before one
	read: boolean, -- Whether the newest reading found a stamp beside the tick drawn
	lag: Figure, -- Milliseconds the tick drawn stands behind the server's clock
	interpolation: Figure, -- Milliseconds of it the interpolation delay makes
	ping: Figure, -- And half the network ping
	rest: Figure, -- And the rest: the server's send delay and a frame
	slot: number?, -- The ghost nearest the crosshair at the newest reading, nil for none
	speed: Figure, -- Its studs a second
	gap: Figure, -- Studs from its drawn feet to its ghost's
	lead: Figure, -- Milliseconds, the gap over the speed, read only while it moves at STILL or faster
}

local Readout = {}

-- A figure with no reading
local function figure(): Figure
	return { last = 0, sum = 0, count = 0 }
end

-- Readings with no figure read, under the server's label given
function Readout.fresh(label: string): Readings
	return {
		label = label,
		read = false,
		lag = figure(),
		interpolation = figure(),
		ping = figure(),
		rest = figure(),
		slot = nil,
		speed = figure(),
		gap = figure(),
		lead = figure(),
	}
end

-- A reading taken into a figure: its newest, and one more toward its mean
local function add(into: Figure, value: number)
	into.last = value
	into.sum += value
	into.count += 1
end

-- A figure's mean, 0 before its first reading
local function mean(of: Figure): number
	return of.count > 0 and of.sum / of.count or 0
end

--[[
    One reading: the lag of the tick drawn behind the server's clock and
    its three parts, from the server's clock at the render time, nil while
    the ring holds no stamp beside it, and the speed, gap and gap over the
    speed of the ghost nearest the crosshair, the last only while it moves
    at STILL or faster
--]]

function Readout.read(readings: Readings, stamp: number?, now: number, nearest: number?, speed: number, gap: number)
	readings.read = stamp ~= nil

	if stamp then
		local lag: number = (now - stamp) * MILLISECONDS
		local interpolation: number = Interpolate.delay() * MILLISECONDS
		local ping: number = Player:GetNetworkPing() * ONE_WAY * MILLISECONDS
		add(readings.lag, lag)
		add(readings.interpolation, interpolation)
		add(readings.ping, ping)
		add(readings.rest, lag - interpolation - ping)
	end

	readings.slot = nearest
	if nearest then
		add(readings.speed, speed)
		add(readings.gap, gap)

		if speed >= STILL then
			add(readings.lead, gap / speed * MILLISECONDS)
		end
	end
end

-- Milliseconds and studs a second, as the readout shows them
local function timeOf(value: number): string
	return string.format(TIME_FIGURE, value)
end

-- Studs, as the readout shows them
local function studsOf(value: number): string
	return string.format(STUDS_FIGURE, value)
end

-- The readout's lines: the server's state, the lag and its parts, and the ghost nearest the crosshair
function Readout.text(readings: Readings): string
	local label: string = readings.label ~= "" and readings.label or NO_LABEL
	local lines: { string } = { `Ghosts, server: {label}` }

	local lag: Figure = readings.lag
	local overall: string = `mean {timeOf(mean(lag))} over {lag.count}`
	if readings.read then
		local interpolation: Figure = readings.interpolation
		local ping: Figure = readings.ping
		local rest: Figure = readings.rest

		table.insert(lines, `Lag {timeOf(lag.last)} ms, {overall}`)
		table.insert(lines, `Interpolation {timeOf(interpolation.last)} ms, mean {timeOf(mean(interpolation))}`)
		table.insert(lines, `Half ping {timeOf(ping.last)} ms, mean {timeOf(mean(ping))}`)
		table.insert(lines, `{REST} {timeOf(rest.last)} ms, mean {timeOf(mean(rest))}`)
	else
		table.insert(lines, `Lag: no stamp beside the tick drawn, {overall}`)
	end

	local slot: number? = readings.slot
	if not slot then
		table.insert(lines, "No ghost near the crosshair")

		return table.concat(lines, "\n")
	end

	local speed: Figure = readings.speed
	local gap: Figure = readings.gap
	local lead: Figure = readings.lead
	local moving: string = speed.last >= STILL and `{timeOf(lead.last)} ms` or "still"
	table.insert(lines, `Slot {slot}: {timeOf(speed.last)} studs/s, mean {timeOf(mean(speed))}`)
	table.insert(lines, `Gap {studsOf(gap.last)} studs, mean {studsOf(mean(gap))} over {gap.count}`)
	table.insert(lines, `Gap/speed {moving}, mean {timeOf(mean(lead))} over {lead.count}`)

	return table.concat(lines, "\n")
end

--[[
    The readout, a label made in code at the bottom left of the screen just
    above the render distance's, in a screen of its own
--]]

function Readout.screen(playerGui: PlayerGui): (ScreenGui, TextLabel)
	local screen: ScreenGui = Instance.new("ScreenGui")
	screen.Name = DRAWN
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Parent = playerGui

	-- The render distance's label stands 28 pixels tall, 16 above the bottom edge, so this one ends 8 above it, tall
	-- enough for the readout's eight lines
	local label: TextLabel = Instance.new("TextLabel")
	label.Name = "Readout"
	label.Text = ""
	label.AnchorPoint = Vector2.new(0, 1)
	label.Position = UDim2.new(0, 16, 1, -52)
	label.Size = UDim2.fromOffset(540, 144)
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.BackgroundTransparency = 0.4
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Font = Enum.Font.Code
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.ZIndex = 1
	label.Parent = screen

	return screen, label
end

--[[
    The button a touch screen with no keyboard turns the ghosts on and off
    by, always on screen in a screen of its own at the top edge, right of
    the live panel's own button there
--]]

function Readout.touchButton(playerGui: PlayerGui): TextButton
	local screen: ScreenGui = Instance.new("ScreenGui")
	screen.Name = `{DRAWN}Button`
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = BUTTON_ORDER
	screen.Parent = playerGui

	local button: TextButton = Instance.new("TextButton")
	button.Name = "Toggle"
	button.Text = "Ghost"
	button.AnchorPoint = Vector2.new(0, 0)
	button.Position = BUTTON
	button.Size = UDim2.fromOffset(96, 40)
	button.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
	button.BackgroundTransparency = 0.25
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 14
	button.ZIndex = 1
	button.Parent = screen

	return button
end

return Readout
