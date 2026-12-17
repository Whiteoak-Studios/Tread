--[[
    G7's shooter: while the dev server's shoot names a hotbar slot, sampled
    commands fire fixture shots at the characters Tread draws, and the
    shooter's own view flies each bullet and reports what it struck
--]]

--!strict
--!native
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Client)

local Ballistics = require(ReplicatedStorage.Shared.Dev.Ballistics)
local Bullets = require(script.Bullets)
local Constants = require(Packages.Tread.Constants)
local Engine = require(Packages.Tread.Step.Engine)
local Merge = require(Packages.Tread.Functions.Merge)
local Placement = require(script.Placement)
local Public = require(Packages.Tread.Step.Public)
local Shapes = require(Packages.Tread.Step.Shapes)
local State = require(Packages.Tread.Step.State)
local Store = require(script.Store)
local Targets = require(script.Targets)
local Types = require(script.Config.Types.Shots)

-- Requiring it finds the module Tread's client already started, as the hitboxes do
local Interpolate = require(Packages.Tread.Client.Interpolate)

local ShotsConfig = require(script.Parent.Config).shots

local EVERY: number = ShotsConfig.every
local SPREAD: number = ShotsConfig.spread
local SEED: number = ShotsConfig.seed
local LEAD: boolean = ShotsConfig.lead
local WEAPONS: { Weapon } = require(ReplicatedStorage.Shared.Dev.BallisticsConfig).weapons
local FRACTION_STEPS: number = require(ReplicatedStorage.Shared.Dev.BallisticsConfig).fractionSteps
local ANGLE_STEPS: number = Constants.ANGLE_STEPS -- A shot's packed yaw and pitch step through a turn in these
local RADIANS_PER_STEP: number = 2 * math.pi / ANGLE_STEPS
local TURN: number = 2 * math.pi
local RENDER_TICKS: number = 2 ^ 16 -- A shot's renderTick holds the low 16 bits of its render tick
local SEQUENCES: number = require(ReplicatedStorage.Shared.Dev.BallisticsConfig).sequences
local COUNTER_WRAP: number = 2 ^ 16 -- The run's counter is a u16
local STOP: number = 0 -- The slot shoot names to stop firing
local CLASS: number = 0 -- The keyboard-and-mouse input class, which no fixture reads
local NO_OFFSET: number = 0 -- A shot's look, and a firing command's, has no head offset to turn or hold to a cone
local NO_PITCH: number = 0 -- The aim pitch pick gives beside no target

type Crossed = Types.Crossed
type Flight = Bullets.Flight
type GameShapes = index<index<Tread.Shared, "hitShapes">, "Stand"> -- One posture's, as the shared table gives them
type Placed = Shapes.Placed
type Posture = State.Posture
type Slot = Tread.Slot
type Weapon = Ballistics.Weapon

-- A shot as the dev table declares it
type Shot = {
	sequence: number,
	class: number,
	renderTick: number,
	fraction: number,
	yaw: number,
	pitch: number,
}

local Running: Tread.Client? = nil

local Postures: { [Posture]: Shapes.Shapes } = Store.postures
local Placings: { [Posture]: Placed } = Store.placings
local Crossings: { [Posture]: Crossed } = Store.crossings
local Spawned: { [number]: Slot } = Store.spawned
local Order: { number } = {} -- The drawn slots in id order, refilled at each shot's pick

local Firing: number = STOP -- The hotbar slot shoot named, STOP while not firing
local Counter: number = 0 -- The run's u16 counter, from 0 at each shoot
local Since: number = 0 -- Samples since the last shot
local Last: number = -1 -- The slot the last shot was aimed at, which the next pick goes round from
local Aim: Random = Random.new(SEED) -- What each shot's throw is drawn from, seeded again at each shoot
local Looking: boolean = false -- Whether this run has fired, so its commands carry the last shot's look
local LookYaw: number = 0 -- The last shot's base look, radians
local LookPitch: number = 0
local Flights: { Flight } = {}
local Frame: RBXScriptConnection? = nil -- Connected only while a bullet flies or firing is on

local Pose: State.State = Store.pose

local placed: (slot: Slot, feet: vector, pitch: number) -> Crossed = Placement.placed
local advance: (flight: Flight, posedAt: number) -> boolean = Bullets.advance

local Shots = {}

-- One drawn frame, after Tread's own: every segment whose time the render time has reached, oldest first
local function frame()
	local client: Tread.Client? = Running
	if not client then
		return
	end

	local now: number = client:getRenderTime()

	for index: number = #Flights, 1, -1 do
		local flight: Flight = Flights[index]

		while flight.due <= now do
			if advance(flight, now) then
				table.remove(Flights, index)
				break
			end
		end
	end

	-- Its connection goes once nothing flies and firing is off
	local connection: RBXScriptConnection? = Frame
	if connection and #Flights == 0 and Firing == STOP then
		connection:Disconnect()
		Frame = nil
	end
end

-- Connects the frame while anything needs it; frame itself lets it go
local function hold()
	if not Frame and (#Flights > 0 or Firing ~= STOP) then
		Frame = RunService.PreRender:Connect(frame)
	end
end

-- The dev server starts firing from a hotbar slot, or stops with STOP; a bullet already in flight still resolves
local function shoot(slot: number)
	Firing = slot

	if slot ~= STOP then
		Counter = 0
		Since = EVERY - 1 -- So the run's first sample fires
		Last = -1
		Aim = Random.new(SEED)
		Looking = false
	end

	hold()
end

--[[
    The next drawn slot after the last one aimed at, in id order and round
    again from the lowest, posed into Pose, with its aim pitch, or nil and 0
    while none is drawn. The shooter's own slot is never one
--]]

local function pick(): (number?, number)
	table.clear(Order)
	for id: number, slot: Slot in Spawned do
		if slot.player ~= Player then
			table.insert(Order, id)
		end
	end

	table.sort(Order)

	local start: number = 1
	for index: number, id: number in Order do
		if id > Last then
			start = index
			break
		end
	end

	for offset: number = 0, #Order - 1 do
		local id: number = Order[(start - 1 + offset) % #Order + 1]
		local shown: boolean, pitch: number = Interpolate.pose(id, Pose)
		if shown then
			Last = id

			return id, pitch
		end
	end

	return nil, NO_PITCH
end

-- A throw of the aim inside a cube of SPREAD either way
local function thrown(): Vector3
	return Vector3.new(
		Aim:NextNumber(-SPREAD, SPREAD),
		Aim:NextNumber(-SPREAD, SPREAD),
		Aim:NextNumber(-SPREAD, SPREAD)
	)
end

--[[
    Fires one shot into a command's shot list from the eye: aimed at the
    middle of the picked target's drawn body capsule, thrown and led, its
    look packed as the server unpacks it and kept as the run's look, and
    claiming the render time on screen. Its first segment is tested here,
    the rest on later frames

    @ targetPitch | the picked target's drawn aim pitch, radians, as pick gave it
--]]

local function fire(client: Tread.Client, shots: { Shot }, id: number, targetPitch: number)
	local slot: Slot = Spawned[id]
	local weapon: Weapon? = WEAPONS[Firing]
	local now: number = client:getRenderTime()
	local eye: Vector3, _: Vector3 = client:getEye()

	local body: Tread.Shape = placed(slot, Pose.position, targetPitch).body
	local aim: Vector3 = (body.from + body.to) / 2 + thrown()
	if LEAD and weapon then
		local flight: number = (aim - eye).Magnitude / weapon.speed
		aim += Engine.toVector3(Pose.velocity) * flight
	end

	local direction: Vector3 = (aim - eye).Unit
	local yaw: number = math.round(math.atan2(-direction.X, -direction.Z) / TURN * ANGLE_STEPS) % ANGLE_STEPS
	local pitch: number = math.round(math.asin(direction.Y) / TURN * ANGLE_STEPS)
	LookYaw = yaw * RADIANS_PER_STEP
	LookPitch = pitch * RADIANS_PER_STEP
	Looking = true

	local look: vector = Public.look(LookYaw, LookPitch, NO_OFFSET, NO_OFFSET, NO_OFFSET)

	local whole: number = math.floor(now)
	local fraction: number = math.floor((now - whole) * FRACTION_STEPS)

	table.insert(shots, {
		sequence = Counter % SEQUENCES,
		class = CLASS,
		renderTick = whole % RENDER_TICKS,
		fraction = fraction,
		yaw = yaw,
		pitch = pitch,
	})

	local flight: Flight = {
		counter = Counter,
		position = eye,
		direction = Engine.toVector3(look),
		weapon = weapon,
		flown = 0,
		due = whole + fraction / FRACTION_STEPS,
	}

	Counter = (Counter + 1) % COUNTER_WRAP

	if not advance(flight, now) then
		table.insert(Flights, flight)
	end
end

--[[
    Starts the shooter once a client: the shared table's rates and hit
    shapes, the drawn slots heard from then on, and the dev server's shoot.
    All three listeners live for the client session, as the exploit kit's
    do, and the frame connects only while a bullet flies or firing is on
--]]

function Shots.start(client: Tread.Client, shared: Tread.Shared)
	if Running then
		error("Shots.start runs once a client, and it has already run", 2)
	end

	Running = client
	Store.simulationRate = shared.rates.simulation
	Store.relayRate = shared.rates.relay

	local hitShapes = shared.hitShapes
	local given: { [Posture]: GameShapes } =
		{ Stand = hitShapes.Stand, Crouch = hitShapes.Crouch, Downed = hitShapes.Downed }

	for posture: Posture, shapes: GameShapes in given do
		Postures[posture] = Shapes.cross(shapes, hitShapes.bend)
		Placings[posture] = Shapes.cross(shapes)

		local zones: { [string]: Tread.Shape } = {}
		for name: string, shape: Tread.Shape in shapes.zones do
			zones[name] = { from = shape.from, to = shape.to, radius = shape.radius }
		end

		Crossings[posture] =
			{ body = { from = shapes.body.from, to = shapes.body.to, radius = shapes.body.radius }, zones = zones }
	end

	client:onSpawned(function (slot: Slot, _: Model)
		Spawned[slot.id] = slot
	end)

	client:onDespawned(function (slot: Slot)
		Spawned[slot.id] = nil
	end)

	Network.shoot.on(shoot)
end

--[[
    The dev game's sample after its input's: the command's shot list
    emptied, since the input reuses it, and while firing the movement held
    at rest and the head level, so the eye a shot leaves from is the
    server's, the held slot set, a shot every EVERY ticks at the next drawn
    target, and the base look held on the last shot's aim
--]]

function Shots.sample(command: Tread.Command)
	local fields: { [string]: any } = command.fields
	local shots: { Shot }? = fields.shots
	if shots then
		table.clear(shots)
	end

	local client: Tread.Client? = Running
	if Firing == STOP or not client then
		return
	end

	command.forward = 0
	command.right = 0
	command.jump = false
	command.crouch = false
	command.sprint = false
	command.lean = 0
	command.headYaw = NO_OFFSET
	command.headPitch = NO_OFFSET
	fields.slot = Firing

	Since += 1
	local id: number?, pitch: number = nil, NO_PITCH
	if Since >= EVERY then
		id, pitch = pick()
	end

	if id ~= nil then
		local list: { Shot } = shots or {}
		fields.shots = list
		Since = 0

		fire(client, list, id, pitch)
		hold()
	end

	-- The server sends a target outside the cone around the newest look it received less often, so it faces its aim
	if Looking then
		command.yaw = LookYaw
		command.pitch = LookPitch
	end
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.Targets = Shots, Targets
local _: typeof(Shots), _: typeof(Targets) = Shots :: Types.Own, Targets :: Types.Targets

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Shots, { Targets }, "Shots")

return Shots :: Types.Shots
