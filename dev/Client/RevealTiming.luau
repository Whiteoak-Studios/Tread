--[[
    The reveal timing's client side: while the Workspace attribute holds a
    window, when each remote player's reveal is first drawn or isn't in time,
    and a steady sample of rigs drawn a while, each sent to the dev server
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Client)

local State = require(Packages.Tread.Step.State)

-- Requiring it finds the module Tread's client already started, whose reveals it hears and whose poses it reads
local Interpolate = require(Packages.Tread.Client.Interpolate)

local TimingConfig = require(script.Parent.Config).timing

local ATTRIBUTE: string = TimingConfig.attribute
local WAIT: number = TimingConfig.wait
local STEADY: number = TimingConfig.steady
local EVERY: number = TimingConfig.every
local RATE: number = TimingConfig.rate.perSecond
local BURST: number = TimingConfig.rate.burst
local STEP_NAME: string = "DevRevealTiming"
local PRIORITY: number = Enum.RenderPriority.Last.Value -- After Tread's frame and the camera, so it reads what they drew
local WINDOW_MAX: number = 2 ^ 16 - 1 -- A window number is a u16 on the attribute and the wire
local UNMEASURED: number = 0 -- What a report holds in each field its kind doesn't measure

type Slot = Tread.Slot
type StepState = State.State
type Kind = "Drawn" | "Undrawn" | "Steady"

-- A reveal heard while a window was open, waiting for its rig's first draw
type Pending = {
	window: number,
	arrived: number, -- The server's clock as this client reads it when the reveal came
	at: number, -- os.clock then
}

-- A remote rig the handle spawned and hasn't despawned since
type Rig = {
	slot: Slot,
	rig: Model,
	since: number, -- os.clock at its spawn
	sampled: number, -- os.clock at its newest steady sample, -math.huge for none since its spawn
}

-- A report waiting for room under the rate, with every field but the sent stamp its fire adds
type Report = {
	window: number,
	kind: Kind,
	slot: number,
	arrived: number,
	drawn: number,
	waited: number,
	render: number,
	x: number,
	z: number,
}

local Running: boolean = false
local Window: number? = nil -- The window the attribute holds, nil between windows
local Pendings: { [number]: Pending } = {} -- By slot, the newest reveal of each
local Rigs: { [number]: Rig } = {} -- By slot
local Queue: { Report } = {} -- Oldest first
local Tokens: number = BURST -- Reports the rate leaves room for now
local Refilled: number = 0 -- os.clock when Tokens was last refilled
local SteadyAt: number = 0 -- os.clock from which the next steady sample may go
local Pose: StepState = State.new()
local Candidates: { Rig } = {}

local RevealTiming = {}

-- A rig's root while it stands drawn, in the Workspace with its slot's pose shown at the render time, nil otherwise
local function rootOf(entry: Rig): BasePart?
	local rig: Model = entry.rig
	local root: BasePart? = rig.PrimaryPart
	if not root or not rig:IsDescendantOf(Workspace) then
		return nil
	end

	local shown: boolean = Interpolate.pose(entry.slot.id, Pose)
	if not shown then
		return nil
	end

	return root
end

-- Queues a report, or warns and drops one holding a NaN, which the event's writer refuses
local function report(made: Report)
	local nan: boolean = made.arrived ~= made.arrived or made.drawn ~= made.drawn or made.waited ~= made.waited
	if nan or made.render ~= made.render or made.x ~= made.x or made.z ~= made.z then
		warn(`The reveal timing dropped slot {made.slot}'s {made.kind} report, which held a NaN`)
		return
	end

	table.insert(Queue, made)
end

-- Fires what waits, oldest first, while the rate leaves room, each stamped with the server's clock as it goes
local function flush(now: number)
	Tokens = math.min(BURST, Tokens + (now - Refilled) * RATE)
	Refilled = now

	while #Queue > 0 and Tokens >= 1 do
		local waiting: Report = table.remove(Queue, 1) :: Report
		Tokens -= 1

		Network.revealDrawn.fire(
			waiting.window,
			waiting.kind,
			waiting.slot,
			Workspace:GetServerTimeNow(),
			waiting.arrived,
			waiting.drawn,
			waiting.waited,
			waiting.render,
			waiting.x,
			waiting.z
		)
	end
end

-- The oldest sample first, a rig never sampled before any other, then the rig drawn longest, then the lower slot
local function sooner(a: Rig, b: Rig): boolean
	if a.sampled ~= b.sampled then
		return a.sampled < b.sampled
	elseif a.since ~= b.since then
		return a.since < b.since
	end

	return a.slot.id < b.slot.id
end

-- One steady sample: of the remote players' rigs drawn STEADY or longer since their spawn, the first by sooner
local function sample(window: number, now: number, server: number, render: number)
	table.clear(Candidates)
	for _, entry: Rig in Rigs do
		if entry.slot.kind == "Player" and now - entry.since >= STEADY then
			table.insert(Candidates, entry)
		end
	end

	table.sort(Candidates, sooner)

	for _, entry: Rig in Candidates do
		local root: BasePart? = rootOf(entry)
		if root then
			entry.sampled = now
			SteadyAt = now + EVERY

			local at: Vector3 = root.Position
			report({
				window = window,
				kind = "Steady",
				slot = entry.slot.id,
				arrived = UNMEASURED,
				drawn = server,
				waited = UNMEASURED,
				render = render,
				x = at.X,
				z = at.Z,
			})

			return
		end
	end
end

--[[
    Each frame, after Tread's frame and the camera: each reveal waiting
    whose rig now stands drawn is reported Drawn, and one WAIT or more after
    it came Undrawn; then a steady sample while a window is open, no report
    waits and EVERY has passed since the last; then what the rate allows
--]]

local function frame(client: Tread.Client)
	local window: number? = Window
	if window == nil and next(Pendings) == nil and #Queue == 0 then
		return
	end

	local now: number = os.clock()
	local server: number = Workspace:GetServerTimeNow()
	local render: number = client:getRenderTime()

	for slot: number, pending: Pending in Pendings do
		local entry: Rig? = Rigs[slot]
		local root: BasePart? = nil
		if entry then
			root = rootOf(entry)
		end

		local waited: number = now - pending.at
		if root then
			Pendings[slot] = nil

			local at: Vector3 = root.Position
			report({
				window = pending.window,
				kind = "Drawn",
				slot = slot,
				arrived = pending.arrived,
				drawn = server,
				waited = waited,
				render = render,
				x = at.X,
				z = at.Z,
			})
		elseif waited >= WAIT then
			Pendings[slot] = nil
			report({
				window = pending.window,
				kind = "Undrawn",
				slot = slot,
				arrived = pending.arrived,
				drawn = UNMEASURED,
				waited = waited,
				render = UNMEASURED,
				x = UNMEASURED,
				z = UNMEASURED,
			})
		end
	end

	if window ~= nil and #Queue == 0 and now >= SteadyAt then
		sample(window, now, server, render)
	end

	flush(now)
end

-- The attribute changed: the window it holds, and on a new one the steady samples from now
local function changed()
	local value: any = Workspace:GetAttribute(ATTRIBUTE)
	local window: number? = nil
	if type(value) == "number" and value % 1 == 0 and value >= 0 and value <= WINDOW_MAX then
		window = value
	elseif value ~= nil then
		warn(`{ATTRIBUTE} holds {value}, not a window number from 0 to {WINDOW_MAX}, so the reveal timing opens none`)
	end

	if window ~= nil and window ~= Window then
		SteadyAt = os.clock()
	end

	Window = window
end

--[[
    Starts the reveal timing once a client, in the frame Tread's client
    starts, so it hears every rig drawn. Its listeners live for the client
    session, and its render step is bound once
--]]

function RevealTiming.start(client: Tread.Client)
	if Running then
		error("RevealTiming.start runs once a client, and it has already run", 2)
	end

	Running = true
	Refilled = os.clock()

	client:onSpawned(function (slot: Slot, rig: Model)
		if slot.player ~= Player then
			Rigs[slot.id] = { slot = slot, rig = rig, since = os.clock(), sampled = -math.huge }
		end
	end)

	client:onDespawned(function (slot: Slot)
		Rigs[slot.id] = nil
	end)

	-- A remote player's reveal heard in a window, the newest of a slot's replacing any older still waiting
	Interpolate.onReveal(function (slot: number, kind: string, player: Instance?)
		local window: number? = Window
		if window == nil or kind ~= "Player" or player == Player then
			return
		end

		Pendings[slot] = { window = window, arrived = Workspace:GetServerTimeNow(), at = os.clock() }
	end)

	Workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(changed)
	RunService:BindToRenderStep(STEP_NAME, PRIORITY, function ()
		frame(client)
	end)

	changed()
end

return RevealTiming
