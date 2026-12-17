--[[
    The line by distance, length and end counts the body set's lenient late
    reveals near and far of the radius, by length and by how each ended with
    its reasons sorted, then the reads' p50 and p95, under the name given
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")

local RADIUS: number = 250 -- Studs, the dev place's antiEsp.nearRadius
local HALF: string = "G8/booted" -- The longest name a run gives the probe
local WIDEST_BYTES: number = 1000 -- The most the line may hold at its widest
local CELL: number = 1000 -- Episodes under each reason of each ending of each group in the widest line
local SEVEN_DIGITS: number = 9999999 -- Each figure's reads in the widest line, as the line prints them
local PRINTS: number = 4 -- Times the widest line prints each reason, under both endings of both groups
local WIDE_FIGURES: number = 6 -- Figures the widest line prints at seven digits, every one it gives

-- Every reason anti-ESP can give, backwards, so a line that kept them as they came would print them unsorted
local REASONS: { string } = { "Untested", "Teammate", "Npc", "Hold", "Hidden", "FailOpen", "Clear" }

-- The known answer, worked out from the episodes and reads below
local HEAD: string = " body lenient late reveals by distance, length and end: "
local NEAR: string =
	"near 3: 2 ticks 2, 3 ticks 1, 4 or more 0, sent 2 (Clear 1, FailOpen 1), unseen 1 (Clear 1), unended 0"
local FAR: string = "far 5: 2 ticks 2, 3 ticks 1, 4 or more 2, sent 3 (Clear 2, Hold 1), unseen 1 (Hidden 1), unended 1"
local WITHIN: string = "near within 250 studs at its start"
local RELAY_READS: string = "relayOver 20.000/21.000, relayLeft 740.000/777.000, farHalved 0.000/0.000"
local ANTI_ESP_READS: string =
	"antiEspTests 3983.000/3983.000, antiEspHidden 2.000/4.000, antiEspFailOpens 50.000/194.000"
local SIX: string = `p50/p95 over the reads {RELAY_READS}, {ANTI_ESP_READS}`
local LINE: string = `G8{HEAD}{NEAR}; {FAR}; {WITHIN}; {SIX}`

local NONE: string = "2 ticks 0, 3 ticks 0, 4 or more 0, sent 0, unseen 0, unended 0"
local NO_RELAY_READS: string = "relayOver 0.000/0.000, relayLeft 0.000/0.000, farHalved 0.000/0.000"
local NO_ANTI_ESP_READS: string = "antiEspTests 0.000/0.000, antiEspHidden 0.000/0.000, antiEspFailOpens 0.000/0.000"
local NO_READS: string = `p50/p95 over the reads {NO_RELAY_READS}, {NO_ANTI_ESP_READS}`
local EMPTY: string = `G8{HEAD}near 0: {NONE}; far 0: {NONE}; {WITHIN}; {NO_READS}`

-- An episode as the probe finds one, with the rest an episode carries
local function episode(
	set: string,
	reading: string,
	distance: number,
	length: number,
	ended: string?,
	endReason: string?
): { [string]: any }
	return {
		set = set,
		reading = reading,
		viewer = "Viewer",
		target = "Target",
		real = false,
		distance = distance,
		point = 1,
		height = 2.5,
		speed = 0,
		start = 1,
		length = length,
		reason = "Hidden",
		hullOnly = false,
		ended = ended,
		endReason = endReason,
	}
end

-- A window's episodes: the body set's lenient ones, each ending's reasons out of order, and two the line leaves out
local function episodes(): { { [string]: any } }
	return {
		episode("body", "lenient", 250, 3, "sent", "FailOpen"),
		episode("body", "lenient", 500, 3, "sent", "Hold"),
		episode("body", "lenient", 100, 2, "sent", "Clear"),
		episode("body", "lenient", 250.01, 2, "sent", "Clear"),
		episode("body", "lenient", 400, 4, "unseen", "Hidden"),
		episode("body", "lenient", 600, 9, nil, nil),
		episode("body", "lenient", 300, 2, "sent", "Clear"),
		episode("body", "lenient", 50, 2, "unseen", "Clear"),
		episode("body", "strict", 100, 2, nil, nil),
		episode("hull", "lenient", 100, 2, "sent", "Clear"),
	}
end

-- The window's reads, farHalved absent, each unsorted
local function samples(): { [string]: { number } }
	return {
		relayOver = { 21, 20, 20 },
		relayLeft = { 777, 740, 740 },
		antiEspTests = { 3983 },
		antiEspHidden = { 4, 3, 2, 1 },
		antiEspFailOpens = { 194, 0, 103, 50 },
	}
end

-- The widest window: every reason under each ending of both groups CELL times, CELL unended, every figure 7 digits
local function widest(): ({ { [string]: any } }, { [string]: { number } })
	local found: { { [string]: any } } = {}
	for _, distance: number in { RADIUS, RADIUS * 2 } do
		for index: number, reason: string in REASONS do
			for _, ended: string in { "sent", "unseen" } do
				local made: { [string]: any } = episode("body", "lenient", distance, 2 + index % 3, ended, reason)
				for _ = 1, CELL do
					table.insert(found, made)
				end
			end
		end

		local open: { [string]: any } = episode("body", "lenient", distance, 9, nil, nil)
		for _ = 1, CELL do
			table.insert(found, open)
		end
	end

	local reads: { [string]: { number } } = {}
	for _, name: string in
		{ "relayOver", "relayLeft", "farHalved", "antiEspTests", "antiEspHidden", "antiEspFailOpens" }
	do
		reads[name] = { SEVEN_DIGITS, SEVEN_DIGITS }
	end

	return found, reads
end

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Reveals: any = loaded.require(server.Reveals)
	local dropped: { string } = loaded.require(server.Config.Live).dropped

	-- 1) Near at the radius and far past it, each by length, ending and reason, then the reads, an absent one 0
	local line: string = Reveals.ends(episodes(), RADIUS, samples())
	if line ~= LINE then
		return false, `The line read "{line}", not "{LINE}"`
	end

	-- 2) The same under a half's name
	local half: string = Reveals.ends(episodes(), RADIUS, samples(), HALF)
	local halfLine: string = `{HALF}{string.sub(LINE, 3)}`
	if half ~= halfLine then
		return false, `Named {HALF}, the line read "{half}", not "{halfLine}"`
	end

	-- 3) A window with none and no reads
	local empty: string = Reveals.ends({}, RADIUS, {})
	if empty ~= EMPTY then
		return false, `An empty window's line read "{empty}", not "{EMPTY}"`
	end

	-- 4) The line by point takes the name too
	local byPoint: string = Reveals.byPoint(episodes())
	local named: string = Reveals.byPoint(episodes(), HALF)
	if string.find(byPoint, "G8 late reveals by the point that opened them: ", 1, true) ~= 1 then
		return false, `The line by point read "{byPoint}" with no name given`
	elseif named ~= `{HALF}{string.sub(byPoint, 3)}` then
		return false, `Named {HALF}, the line by point read "{named}"`
	end

	-- 5) At its widest, every reason printed under each ending of both groups and every figure at seven digits, it
	-- holds at most WIDEST_BYTES
	local found: { { [string]: any } }, reads: { [string]: { number } } = widest()
	local wide: string = Reveals.ends(found, RADIUS, reads, HALF)
	local _, last: number = string.gsub(wide, `{REASONS[1]} {CELL}`, "")
	local _, sevens: number = string.gsub(wide, "9999999%.000/9999999%.000", "")
	if last ~= PRINTS then
		return false, `The widest line printed {REASONS[1]} {last} times, not {PRINTS}`
	elseif sevens ~= WIDE_FIGURES then
		return false, `The widest line printed {sevens} figures at seven digits, not {WIDE_FIGURES}: "{wide}"`
	elseif #wide > WIDEST_BYTES then
		return false, `The widest line held {#wide} B, more than {WIDEST_BYTES}: "{wide}"`
	end

	-- 6) No line the live report keeps matches a pattern it drops
	for _, kept: string in { line, half, empty, wide } do
		for _, pattern: string in dropped do
			if string.find(kept, pattern) then
				return false, `The line "{string.sub(kept, 1, 60)}..." matched the dropped pattern {pattern}`
			end
		end
	end

	return true, nil
end
