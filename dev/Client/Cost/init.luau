--[[
    G5's client side: while the Workspace attribute names a window, times
    each frame's remote-character work by part through Tread's module tables,
    counts what each frame held, and sends its line over the dev scope
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Client)

-- Requiring each finds the module Tread's client already started, whose calls look each wrapped member up in it
local Animate = require(Packages.Tread.Client.Rigs.Animate)
local Client = require(Packages.Tread.Client)
local Interpolate = require(Packages.Tread.Client.Interpolate)
local Predict = require(Packages.Tread.Client.Predict)
local Rigs = require(Packages.Tread.Client.Rigs)

local CostConfig = require(script.Parent.Config).cost
local Frames = require(ReplicatedStorage.Shared.Dev.Frames)
local FramesConfig = require(ReplicatedStorage.Shared.Dev.FramesConfig)
local InterpretedLoop = require(script.Parent.InterpretedLoop)
local NativeLoop = require(script.Parent.NativeLoop)

local Line = require(script.Line)
local Types = require(script.Types)
local Wrappers = require(script.Wrappers)

local ATTRIBUTE: string = CostConfig.attribute
local LONGEST: number = CostConfig.longest
local LIMIT: number = CostConfig.limit
local PERCENTILES: { number } = FramesConfig.percentiles
local DRAWN: number = CostConfig.drawn
local SPLIT: boolean = CostConfig.split
local LOOP_SAMPLES: number = CostConfig.loop.samples
local LOOP_PASSES: number = CostConfig.loop.passes
local LOOP_BYTES: number = CostConfig.loop.bytes
local MICROSECONDS: number = 1e6 -- A second's, which the loops print in
local PERCENT: number = 100 -- Turns a share into the number a pNN label shows
local MEDIAN: number = 0.5 -- The share the median frame is read at
local WORST: number = 1 -- The share whose nearest rank is the largest sample
local TIME_FIGURE: string = "%.3f" -- Milliseconds, and the loops' microseconds, as the line prints them

type Slot = Tread.Slot
type Frame = Types.Frame
type Advance = Types.Advance
type Layer = Types.Layer
type Receive = Types.Receive
type Sample = Types.Sample
type Draw = Types.Draw
type Finish = Types.Finish
type Load = Types.Load
type Build = Types.Build
type Play = Types.Play
type Parts = Types.Parts
type Window = Types.Window
type Paired = Line.Paired

-- A loop the window times, handed its buffer and its passes over it
type Spin = (data: buffer, passes: number) -> number

export type Modules = {
	client: { _frame: Frame }, -- A rendered frame, the owner's prediction inside it
	predict: { frame: Advance },
	rigs: {
		_layer: Layer, -- The drawn rigs' aim, lean and legs, at each simulation step
		_draw: Draw, -- One rig's draw and its Animate calls, its root's move left to the frame's end
		frame: Finish, -- The frame's end: what waited past the caps, the pool's builds, and the one BulkMoveTo
		_animate: Load, -- A rig's tracks loaded, at its first draw
		_build: Build, -- A new clone of the rig template
	},
	interpolate: {
		receive: Receive, -- A relay block taken in
		pose: Sample, -- A remote slot's drawn state at the render time
	},
	animate: { pose: Play }, -- A rig's track picked and played
}

local MODULES: Modules =
	{ client = Client, predict = Predict, rigs = Rigs, interpolate = Interpolate, animate = Animate }

local Running: boolean = false
local Drawn: { [number]: true } = {} -- Each remote rig's slot client:onSpawned named and client:onDespawned hasn't ended
local Count: number = 0 -- How many slots Drawn holds
local Open: Window? = nil -- The window measuring, nil between windows
local Ending: thread? = nil -- The open window's own deadline, which ends it if the attribute never clears

local Cost = {}

--[[
    Opens a window over the modules' tables: each frame's remote work is the
    frame less the owner's prediction inside it, plus the layers and the
    relay's receives since the frame before, read with the clock given, with
    the rigs drawn as count gives them and the heap as memory gives it. With
    the split it also times the pose inside each frame, and the draws with
    the pool's frame end, and counts first draws and track switches. Each
    wrapped member hands its arguments to the one it replaced, and the
    window's restore puts them back
--]]

function Cost.open(
	label: string,
	modules: Modules,
	clock: () -> number,
	count: () -> number,
	memory: () -> number
): Window
	local client: index<Modules, "client"> = modules.client
	local predict: index<Modules, "predict"> = modules.predict
	local rigs: index<Modules, "rigs"> = modules.rigs
	local interpolate: index<Modules, "interpolate"> = modules.interpolate
	local animate: index<Modules, "animate"> = modules.animate

	local frame: Frame = client._frame
	local advance: Advance = predict.frame
	local layer: Layer = rigs._layer
	local receive: Receive = interpolate.receive
	local sample: Sample = interpolate.pose
	local draw: Draw = rigs._draw
	local finish: Finish = rigs.frame
	local load: Load = rigs._animate
	local build: Build = rigs._build
	local play: Play = animate.pose

	local function restore()
		client._frame = frame
		predict.frame = advance
		rigs._layer = layer
		interpolate.receive = receive
		interpolate.pose = sample
		rigs._draw = draw
		rigs.frame = finish
		rigs._animate = load
		rigs._build = build
		animate.pose = play
	end

	local parts: Parts = { pose = {}, draw = {}, receive = {}, layer = {} }
	local window: Window = {
		label = label,
		split = SPLIT,
		remote = {},
		frames = {},
		rates = {},
		drawn = {},
		steps = {},
		blocks = {},
		heap = {},
		parts = parts,
		loads = {},
		clones = {},
		switches = {},
		native = 0,
		interpreted = 0,
		pending = 0,
		receiving = 0,
		predicted = 0,
		posing = 0,
		drawing = 0,
		stepping = 0,
		blocking = 0,
		loading = 0,
		cloning = 0,
		switching = 0,
		restore = restore,
	}

	client._frame = Wrappers.frame(window, frame, clock, count, memory)
	predict.frame = Wrappers.advance(window, advance, clock)
	rigs._layer = Wrappers.layer(window, layer, clock)
	interpolate.receive = Wrappers.receive(window, receive, clock)

	if not SPLIT then
		return window
	end

	interpolate.pose = Wrappers.sample(window, sample, clock)
	rigs._draw = Wrappers.draw(window, draw, clock)
	rigs.frame = Wrappers.finish(window, finish, clock)
	rigs._animate = Wrappers.load(window, load)
	rigs._build = Wrappers.build(window, build)
	animate.pose = Wrappers.play(window, play)

	return window
end

--[[
    Times the native and the interpreted loop in turn, a sample of each at a
    time over one buffer read with the clock given, and keeps each one's
    microseconds a pass at its median sample in the window
--]]

function Cost.loops(window: Window, clock: () -> number, native: Spin, interpreted: Spin)
	local data: buffer = buffer.create(LOOP_BYTES)
	local nativeTimes: { number } = {}
	local interpretedTimes: { number } = {}

	for index: number = 1, LOOP_SAMPLES do
		local began: number = clock()
		native(data, LOOP_PASSES)

		local between: number = clock()
		interpreted(data, LOOP_PASSES)

		local ended: number = clock()
		nativeTimes[index] = (between - began) * MICROSECONDS / LOOP_PASSES
		interpretedTimes[index] = (ended - between) * MICROSECONDS / LOOP_PASSES
	end

	window.native = Frames.percentile(nativeTimes, MEDIAN)
	window.interpreted = Frames.percentile(interpretedTimes, MEDIAN)
end

--[[
    A window's line and whether it measured anything: the player, how they
    play, the frames timed, the frame rate at its low share, the rigs drawn
    and the remote work's spread against its limit, then the frame time's
    spread and worst, the remote work's worst, and the hitches past the
    median's multiple and past the threshold, with the figures added after
    those. A window that timed no frame is refused, since Tread's client
    then reaches its frame some way the wrapper never replaced
--]]

function Cost.summary(window: Window, player: string, input: string): (boolean, string)
	local frames: number = #window.remote
	if frames == 0 then
		return false, `{player} on {input}: refused, no Client._frame call was timed, so the window measured nothing`
	end

	local paired: Paired = Line.pair(window)
	local spiked: number = paired.pastMedian.frames
	local hitched: number = paired.pastHitch.frames

	local labels: string = Frames.labels(PERCENTILES)
	local counts: string = Frames.counted(frames, window.rates)
	local drawn: string = `rigs drawn p{math.round(DRAWN * PERCENT)} {Frames.percentile(window.drawn, DRAWN)}`
	local spread: string = Frames.spread(window.remote, PERCENTILES, TIME_FIGURE)
	local remote: string = `remote ms {labels} {spread} against {LIMIT} ms`
	local frameTimes: string = Frames.times(window.frames)
	local worst: string = `remote ms max {Line.figure(window.remote, WORST)}`
	local hitches: string = Frames.hitches(spiked, hitched, #window.frames)
	local measured: string = `{counts}, {drawn}, {remote}, {frameTimes}, {worst}, {hitches}`

	return true, `{player} on {input}: {measured}, {table.concat(Line.added(window, labels, paired), ", ")}`
end

-- How the player plays, as the line names it
local function inputOf(): string
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		return "touch"
	end

	return "mouse"
end

-- The remote rigs drawn now, which the parallel probes stand in for too
function Cost.drawn(): number
	return Count
end

--[[
    Ends the open window: every wrapped member back, its deadline
    cancelled, the two loops timed, and its line sent, marked unmeasured
    with the failure when one ended it
--]]

local function finish(failure: string?)
	local window: Window? = Open
	if not window then
		return
	end

	Open = nil
	window.restore()

	local ending: thread? = Ending
	if ending then
		Ending = nil
		task.cancel(ending)
	end

	-- Timed with every wrapper back, so no frame the window measured holds the loops
	Cost.loops(window, os.clock, NativeLoop, InterpretedLoop)

	local measured: boolean, line: string = Cost.summary(window, Player.Name, inputOf())
	if failure then
		measured = false
		line = `{line}, then {failure}`
	end

	Network.clientCost.fire(window.label, measured, line)
end

-- The open window's deadline passed with the attribute still set
local function expire()
	Ending = nil
	finish(`it passed its {LONGEST} s deadline with {ATTRIBUTE} still set`)
end

-- The attribute changed: a window it no longer names ends, and a label it now holds opens one
local function changed()
	local label: any = Workspace:GetAttribute(ATTRIBUTE)
	local window: Window? = Open
	if window and label ~= window.label then
		finish(nil)
	end

	if type(label) == "string" and not Open then
		Open = Cost.open(label, MODULES, os.clock, Cost.drawn, gcinfo)
		Ending = task.delay(LONGEST, expire)
	end
end

--[[
    Starts the cost once a client, in the frame Tread's client starts, so
    it counts every remote rig drawn. Its three listeners live for the
    client session, and each window's wrappers go when it ends
--]]

function Cost.start(client: Tread.Client)
	if Running then
		error("Cost.start runs once a client, and it has already run", 2)
	end

	Running = true

	client:onSpawned(function (slot: Slot, _: Model)
		if slot.player ~= Player and not Drawn[slot.id] then
			Drawn[slot.id] = true
			Count += 1
		end
	end)

	client:onDespawned(function (slot: Slot)
		if Drawn[slot.id] then
			Drawn[slot.id] = nil
			Count -= 1
		end
	end)

	Workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(changed)
end

return Cost
