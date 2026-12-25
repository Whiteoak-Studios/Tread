--[[
    The line each crossing of the gap check prints, from the ticks the
    server saw and the client's frames, and the lists of numbers in it
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GapLine = require(ReplicatedStorage.Shared.Dev.GapLine)
local Types = require(ServerScriptService.Server.Config.Types.Gap)

local NONE: string = "-" -- A reading the crossing never gave
local RENDER_FIGURE: string = "%.2f" -- A render time, in relay ticks
local PLACE_FIGURE: string = "(%.2f, %.2f)" -- A rig's place across the ground
local HOLD_FIGURE: string = "%.2f s" -- The hold, in seconds
local SEPARATOR: string = ", " -- Between the parts of one line

type Capture = GapLine.Capture
type Crossing = Types.Crossing
type Frame = GapLine.Frame
type Place = GapLine.Place

local Text = {}

-- Numbers as a line lists them, such as a reveal's past ages or a crossing's ticks
local function list(values: { number }): string
	local parts: { string } = {}
	for _, value: number in values do
		table.insert(parts, tostring(value))
	end

	return table.concat(parts, ", ")
end

Text.list = list

-- A reading as a line gives it, a dash for one the crossing never gave
local function text(value: number?): string
	if value == nil then
		return NONE
	end

	return tostring(value)
end

-- The frames' drawn and undrawn runs, each by the render times it spans
local function runs(frames: { Frame }): string
	local parts: { string } = {}
	local from: number = 1

	for index: number = 2, #frames + 1 do
		local frame: Frame? = frames[index]
		local first: Frame = frames[from]
		if frame == nil or frame.drawn ~= first.drawn then
			local state: string = first.drawn and "on" or "off"
			local span: string =
				`{string.format(RENDER_FIGURE, first.render)}-{string.format(RENDER_FIGURE, frames[index - 1].render)}`
			table.insert(parts, `{state} {span}`)
			from = index
		end
	end

	if #parts == 0 then
		return "no frames"
	end

	return table.concat(parts, " ")
end

-- A rig's place as a line gives it, a dash for none
local function placeText(place: Place?): string
	if place == nil then
		return NONE
	end

	return string.format(PLACE_FIGURE, place.x, place.z)
end

-- The client's part of a crossing's line, or why it is missing
local function clientPart(crossing: Crossing): string
	local capture: Capture? = crossing.client
	if not capture then
		return `client missing: {crossing.missing or "no line came"}`
	end

	local arrival: number? = capture.arrival
	local arrived: string = "no reveal arrived"
	if arrival ~= nil then
		local frame: Frame? = capture.frames[arrival]
		local render: string = NONE
		if frame then
			render = string.format(RENDER_FIGURE, frame.render)
		end

		arrived = `reveal arrived at render {render}, frame {arrival}`
	end

	local drawnAt: number? = crossing.drawnAt
	local drawn: string = "never drawn after it"
	if drawnAt ~= nil and arrival ~= nil then
		drawn = `drawn at frame {drawnAt} ({drawnAt - arrival} after)`
	end

	local unwatched: { number }? = crossing.unwatched
	local unseen: string = `unwatched {NONE}`
	if unwatched then
		unseen = `unwatched {#unwatched}`
		if #unwatched > 0 then
			unseen = `{unseen} (ticks {list(unwatched)})`
		end
	end

	local parts: { string } = {
		`client {#capture.frames} frames`,
		arrived,
		drawn,
		runs(capture.frames),
		`frozen at {placeText(capture.frozen)}`,
		`thawed at {placeText(capture.thawed)}`,
		`lateFrames {text(crossing.late)} (hull set {text(crossing.hullLate)})`,
		unseen,
		`jump behind the walls {crossing.jump == true}`,
	}

	if capture.cut > 0 then
		table.insert(parts, `{capture.cut} frames cut`)
	end

	return table.concat(parts, SEPARATOR)
end

--[[
    A crossing's line: when the exact rays entered the gap, when anti-ESP
    found it and how far ahead, the reveal that rode with its past, the
    client's frames and their judgment, when the rays closed and the hide
    rode, the hold from the last Clear to it, and G8's episodes

    @ rate | relay ticks a second, which the hold counts seconds by
    @ pastOn | whether the server's relay.past is on, without which no reveal carries a past
--]]

function Text.line(crossing: Crossing, rate: number, pastOn: boolean): string
	local direction: string = crossing.direction > 0 and "+Z" or "-Z"
	local head: string = `GapCrossing {crossing.pass} ({crossing.kind}) crossing {crossing.index} along {direction}`

	local entered: number? = crossing.entered
	local found: number? = crossing.found
	local ahead: string = ""
	if entered ~= nil and found ~= nil then
		ahead = ` ({found - entered} from entered)`
	end

	local past: { number }? = crossing.past
	local carried: string = "no reveal rode"
	if crossing.rode ~= nil and past then
		carried = `rode {crossing.rode} with past {#past}`
		if #past > 0 then
			carried = `{carried} (ages {list(past)})`
		end

		if not pastOn then
			carried = `{carried} (relay.past is off)`
		end
	end

	local hold: string = NONE
	local hideRode: number? = crossing.hideRode
	local lastClear: number? = crossing.lastClear
	if hideRode ~= nil and lastClear ~= nil then
		hold = string.format(HOLD_FIGURE, (hideRode - lastClear) / rate)
	end

	local parts: { string } = {
		`entered {text(entered)} (body {text(crossing.bodyEntered)})`,
		`found {text(found)}{ahead}`,
		carried,
		clientPart(crossing),
		`closed {text(crossing.closed)} (body {text(crossing.bodyClosed)})`,
		`hide rode {text(hideRode)}, hold {hold} from the last Clear`,
		`G8 body episodes lenient {crossing.lenient} strict {crossing.strict}`,
	}

	return `{head}: {table.concat(parts, SEPARATOR)}`
end

return Text
