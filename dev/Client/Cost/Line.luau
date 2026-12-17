--[[
    The cost line's figures past the ones every window prints: its frames
    paired by place, what its slow frames held, and the remote work's parts,
    steps, relay blocks, loops, first draws and track switches
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CostConfig = require(script.Parent.Parent.Config).cost
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local FramesConfig = require(ReplicatedStorage.Shared.Dev.FramesConfig)

local Types = require(script.Parent.Types)

local PERCENTILES: { number } = FramesConfig.percentiles
local BLOCKS: number = CostConfig.blocks
local SWITCHES: { number } = CostConfig.switches
local LOOP_BYTES: number = CostConfig.loop.bytes
local PERCENT: number = 100 -- Turns a share into the number a pNN label shows
local MEDIAN: number = 0.5 -- The share the median frame is read at
local WORST: number = 1 -- The share whose nearest rank is the largest sample
local TIME_FIGURE: string = "%.3f" -- Milliseconds, and the loops' microseconds, as the line prints them
local RATIO_FIGURE: string = "%.2f" -- The interpreted loop's time over the native one's
local COUNT_FIGURE: string = "%d" -- Calls a frame
local UNSPLIT: string = "split off, so no pose, draw, first draw or track switch was wrapped" -- Ends an unsplit line

type Parts = Types.Parts
type Slow = Frames.Slow
type Window = Types.Window

-- What one set of slow frames held, each a count of its frames
type Held = { frames: number, blocks: number, drops: number, firsts: number, switches: number }

-- What the pass over a window's frames, each by its place, gives the line
export type Paired = {
	blockRemote: { number }, -- The remote work of each frame with a relay block in its delta
	blockFrames: { number }, -- And its frame time
	otherRemote: { number }, -- Those of each frame without one
	otherFrames: { number },
	rest: { number }, -- The remote work each frame's parts leave, with the split
	busy: number, -- The window's median track switches a frame, 0 without the split
	pastMedian: Held, -- What the frames past the median's multiple held
	pastHitch: Held, -- And those past the threshold
}

local Line = {}

-- The samples at a share by nearest rank, in milliseconds as the line prints them. It sorts the list in place
function Line.figure(samples: { number }, share: number): string
	return string.format(TIME_FIGURE, Frames.percentile(samples, share))
end

-- The samples' sum
local function total(samples: { number }): number
	local sum: number = 0
	for _, value: number in samples do
		sum += value
	end

	return sum
end

-- Counts a slow frame into its set: a relay block in its delta, a heap drop since the frame before, and with the
-- split a first draw and more track switches than the window's median
local function hold(into: Held, window: Window, index: number, busy: number)
	into.frames += 1

	if window.blocks[index] > 0 then
		into.blocks += 1
	end

	if Frames.dropped(window.heap, index) then
		into.drops += 1
	end

	if window.split and window.loads[index] + window.clones[index] > 0 then
		into.firsts += 1
	end

	if window.split and window.switches[index] > busy then
		into.switches += 1
	end
end

--[[
    Pairs each frame's samples by their place, before any list is sorted:
    the frames with a relay block apart from the rest, each frame's rest
    with the split, and what the slow frames held
--]]

function Line.pair(window: Window): Paired
	local split: boolean = window.split
	local busy: number = 0
	if split then
		busy = Frames.percentile(table.clone(window.switches), MEDIAN)
	end

	local paired: Paired = {
		blockRemote = {},
		blockFrames = {},
		otherRemote = {},
		otherFrames = {},
		rest = {},
		busy = busy,
		pastMedian = { frames = 0, blocks = 0, drops = 0, firsts = 0, switches = 0 },
		pastHitch = { frames = 0, blocks = 0, drops = 0, firsts = 0, switches = 0 },
	}

	local parts: Parts = window.parts
	for index: number, remote: number in window.remote do
		local frame: number = window.frames[index]

		if window.blocks[index] > 0 then
			table.insert(paired.blockRemote, remote)
			table.insert(paired.blockFrames, frame)
		else
			table.insert(paired.otherRemote, remote)
			table.insert(paired.otherFrames, frame)
		end

		if split then
			local timed: number = parts.pose[index] + parts.draw[index] + parts.receive[index] + parts.layer[index]
			table.insert(paired.rest, remote - timed)
		end
	end

	local slow: Slow = Frames.slow(window.frames)
	for _, index: number in slow.pastMedian do
		hold(paired.pastMedian, window, index, busy)
	end

	for _, index: number in slow.pastHitch do
		hold(paired.pastHitch, window, index, busy)
	end

	return paired
end

-- What a set of slow frames held, as the line prints it
local function heldOf(set: Held, past: string, split: boolean, busy: number): string
	local held: string = `of the {set.frames} past {past}, {set.blocks} had a relay block`
	if not split then
		return `{held} and {set.drops} followed a heap drop`
	end

	local switched: string = `{set.switches} more than {busy} track switches`

	return `{held}, {set.drops} followed a heap drop, {set.firsts} had a first draw and {switched}`
end

--[[
    The figures after the ones every window has printed: the remote work's
    parts with the split, the simulation steps a frame, the frames with a
    relay block apart from the rest, the two loops, the first draws and the
    track switches with the split, and what each set of hitches held
--]]

function Line.added(window: Window, labels: string, paired: Paired): { string }
	local split: boolean = window.split
	local median: string = `p{math.round(MEDIAN * PERCENT)}`
	local share: string = `p{math.round(BLOCKS * PERCENT)}`

	local steps: string = `{Frames.percentile(window.steps, MEDIAN)}, max {Frames.percentile(window.steps, WORST)}`
	local blockRemote: string = Line.figure(paired.blockRemote, BLOCKS)
	local withBlock: string = `{#paired.blockFrames} frames with a relay block at remote ms {share} {blockRemote}`
	local blockFrame: string = `frame ms {share} {Line.figure(paired.blockFrames, BLOCKS)}`
	local others: string = `{Line.figure(paired.otherRemote, BLOCKS)} and {Line.figure(paired.otherFrames, BLOCKS)}`

	local ratio: number = 0
	if window.native > 0 then
		ratio = window.interpreted / window.native
	end

	local native: string = `{median} {string.format(TIME_FIGURE, window.native)}`
	local interpreted: string = `interpreted {string.format(TIME_FIGURE, window.interpreted)}`
	local loops: string = `{native}, {interpreted}, interpreted/native {string.format(RATIO_FIGURE, ratio)}`

	local stepped: string = `simulation steps a frame {median} {steps}`
	local blocks: string = `{withBlock} and {blockFrame}, {#paired.otherFrames} without at {others}`
	local looped: string = `native loop µs a pass of {LOOP_BYTES} B {loops}`
	local spiked: string = heldOf(paired.pastMedian, Frames.pastMedian, split, paired.busy)
	local hitched: string = heldOf(paired.pastHitch, Frames.pastHitch, split, paired.busy)

	if not split then
		return { stepped, blocks, looped, spiked, hitched, UNSPLIT }
	end

	local parts: Parts = window.parts
	local pose: string = `pose {Frames.spread(parts.pose, PERCENTILES, TIME_FIGURE)}`
	local draw: string = `draw {Frames.spread(parts.draw, PERCENTILES, TIME_FIGURE)}`
	local receive: string = `receive {Frames.spread(parts.receive, PERCENTILES, TIME_FIGURE)}`
	local layer: string = `layer {Frames.spread(parts.layer, PERCENTILES, TIME_FIGURE)}`
	local rest: string = `rest {Frames.spread(paired.rest, PERCENTILES, TIME_FIGURE)}`

	local loads: string = `{total(window.loads)} track loads, at most {Frames.percentile(window.loads, WORST)} a frame`
	local clones: string = `{total(window.clones)} clones, at most {Frames.percentile(window.clones, WORST)} a frame`
	local switches: string = Frames.spread(window.switches, SWITCHES, COUNT_FIGURE)
	local switched: string = `{switches}/{Frames.percentile(window.switches, WORST)}`

	return {
		`remote parts ms {labels} {pose}, {draw}, {receive}, {layer}, {rest}`,
		stepped,
		blocks,
		looped,
		`first draws {loads}, and {clones}`,
		`track switches a frame {Frames.labels(SWITCHES)}/max {switched}`,
		spiked,
		hitched,
	}
end

return Line
