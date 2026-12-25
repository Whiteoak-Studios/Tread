--[[
    Where each anti-ESP test's rays run: a viewer's eye for the slice, and
    from it to a player target's aim points for its posture or to a
    sleeper's or body's lying box
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Config)
local Connections = require(script.Parent.Parent.Connections)
local Eye = require(script.Parent.Parent.Parent.Step.Eye)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Pairs = require(script.Parent.Pairs)
local Relay = require(script.Parent.Parent.Relay)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.AntiEsp)

local ACROSS: vector = vector.create(1, 0, 0) -- The side points' axis toward a target straight above or below the eye

type Aim = Types.Aim
type LyingBox = State.LyingBox
type Posture = State.Posture
type ServerSettings = Config.ServerSettings
type Settings = State.Settings
type Sight = Types.Sight
type State = State.State
type Viewer = Relay.Viewer
type World = State.World

local Sights: { Sight } = Store.sights
local PairSights: { number } = Store.pairSights
local PairSlots: { number } = Store.pairSlots
local PairLying: { boolean } = Store.pairLying
local ChangesOf: { number } = Store.changesOf
local Origins: { vector } = Store.origins
local Ends: { vector } = Store.ends

-- The server settings as the aims read them
local Aims: { [Posture]: Aim } = {}
local LyingRays: number = 0
local LookAheadMin: number = 0
local LookAheadMax: number = 0

local unlink: (pair: number) -> () = Pairs.unlink

local Rays = {}

--[[
    Takes each posture's aim points as start read them, the rays a
    sleeper's test has and the look-ahead's clamp from the server settings
--]]

function Rays.start(server: ServerSettings, aims: { [Posture]: Aim }, lyingRays: number)
	Aims = aims
	LyingRays = lyingRays
	LookAheadMin = server.antiEsp.lookAheadMin
	LookAheadMax = server.antiEsp.lookAheadMax
end

-- Whether two vectors hold the same bits: equal, with each zero's sign the same, which one over it tells apart
local function same(a: vector, b: vector): boolean
	return a == b and 1 / a == 1 / b
end

--[[
    A viewer's rays for this slice: its body's cleared eye, found once a
    tick of the world's and again after its slot changes or moves, and its
    body's move over the look-ahead, its round trip held to the settings'
    clamp, or where it stands with no move while it has no body. With
    verdict memory on, a change to either moves the viewer's stamp on
--]]

local function see(sight: Sight, world: World)
	local viewer: Viewer = sight.viewer
	local own: number? = viewer.slot
	local body: State? = nil
	local changes: number = 0
	if own ~= nil then
		body = Store.bodies[own]
		changes = ChangesOf[own + 1]
	end

	local lookAhead: number = LookAheadMin
	local connection: Connections.Connection? = Connections.get(viewer.key)
	if connection then
		lookAhead = math.clamp(connection:rtt(), LookAheadMin, LookAheadMax)
	end

	local eye: vector = viewer.position
	local drift: vector = vector.zero

	if body then
		-- A body steps only on the world's ticks, so its eye holds until the next one
		local tick: number = world.clock
		if
			sight.clearedFor ~= body
			or sight.clearedTick ~= tick
			or sight.clearedChanges ~= changes
			or sight.clearedGeometry ~= Store.geometry
		then
			sight.cleared = Eye.clear(body, world)
			sight.clearedFor = body
			sight.clearedTick = tick
			sight.clearedChanges = changes
			sight.clearedGeometry = Store.geometry
		end

		eye = sight.cleared
		drift = body.velocity * lookAhead
	end

	if Store.remembering and not (same(eye, sight.eye) and same(drift, sight.drift)) then
		sight.stamp += 1
	end

	sight.eye = eye
	sight.drift = drift
	sight.lookAhead = lookAhead
	sight.slice = Store.slice
end
Rays.see = see

--[[
    Fills this test's rays from an eye to a player target's aim points for
    its posture, a swimming body taking a crouched one's as its hull does,
    and gives how many. Each ends side studs to the viewer's right of the
    feet raised by up, pushed further out along its side by how far the
    target moves over the look-ahead, and the leading point's ray runs from
    the eye moved by drift to its end moved by the target's velocity
--]]

local function aimRays(eye: vector, drift: vector, lookAhead: number, target: State): number
	local posture: Posture = target.posture
	if posture == "Stand" and target.mode == "Swim" then
		posture = "Crouch"
	end

	local points: Aim = Aims[posture]
	local feet: vector = target.position
	local velocity: vector = target.velocity
	local reach: number = vector.magnitude(velocity) * lookAhead -- How far a side point is pushed out
	local moved: vector = eye + drift

	-- Level across the line to the target, the same to its feet as to its hull's center straight above them
	local x: number = feet.x - eye.x
	local z: number = feet.z - eye.z
	local level: number = math.sqrt(x * x + z * z)

	local right: vector = ACROSS
	if level > 0 then
		right = vector.create(-z / level, 0, x / level)
	end

	for index: number = 1, points.count do
		local side: number = points.sides[index]
		side += math.sign(side) * reach

		local finish: vector =
			vector.create(feet.x + right.x * side, feet.y + points.ups[index], feet.z + right.z * side)
		if points.leads[index] then
			Origins[index] = moved
			Ends[index] = finish + velocity * lookAhead
		else
			Origins[index] = eye
			Ends[index] = finish
		end
	end

	return points.count
end
Rays.aimRays = aimRays

--[[
    Fills this test's rays from the eye to a sleeper's or body's lying box
    at its lift: its head at the end ahead along its facing, its chest at
    the middle and its feet at the end behind
--]]

local function aimLying(sight: Sight, target: State, settings: Settings)
	local shape: LyingBox = settings.lyingBox
	local eye: vector = sight.eye
	local feet: vector = target.position
	local half: number = shape.length / 2
	local center: vector = vector.create(feet.x, feet.y + shape.lift, feet.z)
	local along: vector = vector.create(-Math.sin(target.facing) * half, 0, -Math.cos(target.facing) * half)

	Origins[1] = eye
	Ends[1] = center + along
	Origins[2] = eye
	Ends[2] = center
	Origins[3] = eye
	Ends[3] = center - along
end

--[[
    Aims one due pair's test: finds its viewer's eye for this slice, takes
    a sleeper's or body's pair out of its group until its test settles, and
    fills the test's rays, giving how many there are
--]]

function Rays.aim(pair: number, world: World): number
	local sight: Sight = Sights[PairSights[pair]]
	if sight.slice ~= Store.slice then
		see(sight, world)
	end

	local target: State = Store.bodies[PairSlots[pair]]

	-- Out of its group while its rays are out, so no walk of its viewer's makes it due again in flight
	if PairLying[pair] then
		unlink(pair)
		aimLying(sight, target, world.settings)

		return LyingRays
	end

	return aimRays(sight.eye, sight.drift, sight.lookAhead, target)
end

return Rays
