--[[
    The members a cost window puts on Tread's module tables in place of the
    ones it wraps: each times or counts its call into the window and hands
    its arguments to the member it replaced
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CostConfig = require(script.Parent.Parent.Config).cost
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)

local Types = require(script.Parent.Types)

local SPLIT: boolean = CostConfig.split
local MILLISECONDS: number = Frames.MILLISECONDS -- A second's, which the remote work and the frame times print in

type Advance = Types.Advance
type Build = Types.Build
type Draw = Types.Draw
type Finish = Types.Finish
type Frame = Types.Frame
type Layer = Types.Layer
type Load = Types.Load
type Parts = Types.Parts
type Play = Types.Play
type Receive = Types.Receive
type Sample = Types.Sample
type Window = Types.Window

local Wrappers = {}

--[[
    Every window's frame: its remote work is the frame less the owner's
    prediction inside it, plus the layers and receives since the frame
    before, read with the clock given, kept with the frame's delta, the rigs
    drawn as count gives them and the heap as memory gives it, and with the
    split the frame's parts and what ran in its delta
--]]

function Wrappers.frame(
	window: Window,
	frame: Frame,
	clock: () -> number,
	count: () -> number,
	memory: () -> number
): Frame
	local parts: Parts = window.parts

	return function (self: any, dt: number)
		-- What ran since the frame before began lies in this one's delta, so those counts close as it begins
		local kilobytes: number = memory()
		local steps: number, blocks: number = window.stepping, window.blocking
		local loads: number, clones: number, switches: number = window.loading, window.cloning, window.switching
		window.stepping, window.blocking, window.loading, window.cloning, window.switching = 0, 0, 0, 0, 0
		window.predicted, window.posing, window.drawing = 0, 0, 0

		local started: number = clock()
		frame(self, dt)

		local spent: number = clock() - started - window.predicted + window.pending
		table.insert(window.remote, spent * MILLISECONDS)
		table.insert(window.frames, dt * MILLISECONDS)
		table.insert(window.drawn, count())
		table.insert(window.steps, steps)
		table.insert(window.blocks, blocks)
		table.insert(window.heap, kilobytes)

		if dt > 0 then
			table.insert(window.rates, Frames.rate(dt))
		end

		if SPLIT then
			table.insert(parts.pose, window.posing * MILLISECONDS)
			table.insert(parts.draw, window.drawing * MILLISECONDS)
			table.insert(parts.receive, window.receiving * MILLISECONDS)
			table.insert(parts.layer, (window.pending - window.receiving) * MILLISECONDS)
			table.insert(window.loads, loads)
			table.insert(window.clones, clones)
			table.insert(window.switches, switches)
		end

		window.pending = 0
		window.receiving = 0
	end
end

-- Every window's owner's prediction, timed inside the frame running, which leaves it out of the remote work
function Wrappers.advance(window: Window, advance: Advance, clock: () -> number): Advance
	return function (dt: number)
		local started: number = clock()
		advance(dt)
		window.predicted += clock() - started
	end
end

-- Every window's layer at a simulation step, timed into what the next frame holds and counted
function Wrappers.layer(window: Window, layer: Layer, clock: () -> number): Layer
	return function (self: any, dt: number?)
		local started: number = clock()
		layer(self, dt)
		window.pending += clock() - started
		window.stepping += 1
	end
end

-- Every window's receive of a relay block, timed into what the next frame holds and counted
function Wrappers.receive(window: Window, receive: Receive, clock: () -> number): Receive
	return function (data: buffer)
		local started: number = clock()
		receive(data)

		local spent: number = clock() - started
		window.pending += spent
		window.receiving += spent
		window.blocking += 1
	end
end

-- The split's pose. A pose or a draw outside a frame is timed too, and the next frame's start drops it, as no remote
-- work holds it
function Wrappers.sample(window: Window, sample: Sample, clock: () -> number): Sample
	return function (slot: number, into: any): (boolean, number, number, number)
		local started: number = clock()
		local shown: boolean, pitch: number, headYaw: number, headPitch: number = sample(slot, into)
		window.posing += clock() - started

		return shown, pitch, headYaw, headPitch
	end
end

-- The split's draw of one rig, timed
function Wrappers.draw(window: Window, draw: Draw, clock: () -> number): Draw
	return function (self: any, entry: any, state: any, distance: number, pitch: number, back: number, facing: number)
		local started: number = clock()
		draw(self, entry, state, distance, pitch, back, facing)
		window.drawing += clock() - started
	end
end

-- The split's frame end, which joins the draw, a draw it grants counted once, inside it
function Wrappers.finish(window: Window, finish: Finish, clock: () -> number): Finish
	return function (self: any)
		local started: number = clock()
		local drawing: number = window.drawing
		finish(self)
		window.drawing = drawing + clock() - started
	end
end

-- The split's track load at a rig's first draw, counted
function Wrappers.load(window: Window, load: Load): Load
	return function (self: any, entry: any): any
		window.loading += 1

		return load(self, entry)
	end
end

-- The split's new clone of the rig template, counted
function Wrappers.build(window: Window, build: Build): Build
	return function (self: any): any
		window.cloning += 1

		return build(self)
	end
end

-- The split counts locomotion switches, a rig's first track among them. A turn overlays its idle track
function Wrappers.play(window: Window, play: Play): Play
	return function (animated: any, state: any, full: boolean, speed: number?, step: any, sleeping: boolean?)
		local playing: any = animated.playing
		play(animated, state, full, speed, step, sleeping)

		if animated.playing ~= playing then
			window.switching += 1
		end
	end
end

return Wrappers
