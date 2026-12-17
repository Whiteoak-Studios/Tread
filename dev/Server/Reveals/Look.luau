--[[
    Each observed viewer's look on a relay tick: every unsent enemy tested
    from its eye at anti-ESP's body points and at its hull's, tracked into
    the episodes found, and a real player's pairs timed
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Engine = require(Packages.Tread.Step.Engine)

-- Requiring it finds the module the running server started, whose aim the body set tests
local AntiEsp = require(Packages.Tread.Server.AntiEsp)

local Common = require(script.Parent.Common)
local Episodes = require(script.Parent.Episodes)
local RevealShapes = require(ServerScriptService.Server.Config.Types.RevealShapes)
local Ticks = require(script.Parent.Ticks)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

local CHECK: number = require(ServerScriptService.Server.Config.Reveals).check
local INSET: number = require(ServerScriptService.Server.Config.Reveals).inset
local GRACE: number = require(ServerScriptService.Server.Config.Reveals).grace
local SLOT_IDS: number = Common.SLOT_IDS
local POINTS: { Vector3 } = Common.POINTS

type Aimed = Types.Aimed
type Blocked = Types.Blocked
type Episode = RevealShapes.Episode
type Looking = Types.Looking
type Pair = RevealShapes.Pair
type Sighting = RevealShapes.Sighting
type Stamp = Types.Stamp
type Viewing = Types.Viewing
type Watch = Types.Watch

-- One test's aim ends, and the fields of its target's step state that AntiEsp.aimPoints reads, refilled by each test
local Ends: { vector } = {}
local AimTarget: Aimed = { position = vector.zero, velocity = vector.zero, posture = "Stand", mode = "Ground" }

local Look = {}

--[[
    The hull set's test: rays from the eye to the hull's center and then its
    eight corners, each pulled inset studs inside, and whether one was open,
    with the rays cast, the test stopping at the first open one, so a
    visible hull's count is its open point's index in POINTS
--]]

local function hullVisible(eye: Vector3, box: Tread.Box, blocked: Blocked, inset: number): (boolean, number)
	local half: Vector3 = box.size / 2 - Vector3.one * inset
	local origin: vector = Engine.toVector(eye)

	for index: number, share: Vector3 in POINTS do
		local point: Vector3 = box.cframe * (half * share)
		if not blocked(origin, Engine.toVector(point - eye)) then
			return true, index
		end
	end

	return false, #POINTS
end

Look.visible = hullVisible

--[[
    The body set's test: rays from the eye to the first count aim ends, and
    whether one was open, with the rays cast, the test stopping at the first
    open one, so a visible body's count is its open point's index
--]]

local function bodyVisible(eye: vector, ends: { vector }, count: number, blocked: Blocked): (boolean, number)
	for index: number = 1, count do
		if not blocked(eye, ends[index] - eye) then
			return true, index
		end
	end

	return false, count
end

Look.bodyVisible = bodyVisible

-- Fills in place the fields of the step's state AntiEsp.aimPoints reads from a public state
local function adapt(into: Aimed, state: Tread.State)
	into.position = Engine.toVector(state.root)
	into.velocity = Engine.toVector(state.velocity)
	into.posture = state.posture
	into.mode = state.mode
end

Look.adapt = adapt

--[[
    Tests an unsent target from a viewer's eye on both sets and refills each
    set's sighting with what it found: the body set at the points anti-ESP
    aims at for the pair with no look-ahead, and the hull set at its
    standing box, a hull sighting hull only while no body point is open
--]]

local function sight(body: Sighting, hull: Sighting, eye: Vector3, target: Tread.State, blocked: Blocked)
	local from: vector = Engine.toVector(eye)
	adapt(AimTarget, target)

	-- A cast, since the step's state has fields aimPoints never reads
	local count: number = AntiEsp.aimPoints(from, AimTarget :: any, Ends)
	local bodyOpen: boolean, bodyPoint: number = bodyVisible(from, Ends, count, blocked)

	local box: Tread.Box = target.standingBox
	local hullOpen: boolean, hullPoint: number = hullVisible(eye, box, blocked, INSET)
	local half: number = box.size.Y / 2 -- The box stands on the feet, its center half its height up

	local velocity: Vector3 = target.velocity
	local distance: number = (target.hullCenter - eye).Magnitude
	local speed: number = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

	body.visible = bodyOpen
	body.distance = distance
	body.point = bodyPoint
	body.height = Ends[bodyPoint].y - AimTarget.position.y
	body.speed = speed

	hull.visible = hullOpen
	hull.distance = distance
	hull.point = hullPoint
	hull.height = half + (half - INSET) * POINTS[hullPoint].Y
	hull.speed = speed
	hull.hullOnly = not bodyOpen
end

Look.sight = sight

-- A character's slot and generation, which its handle keeps private, kept beside Functions/LifeOf since the look reads
-- it for every pair each tick
local function lifeOf(character: Tread.Character): (number, number)
	local inner: any = character
	return inner._slot, inner._generation
end

-- Whether the body set's test, at the points anti-ESP aims at with no look-ahead, finds a ray from an eye open
local function bodyOpen(eye: Vector3, target: Tread.State, blocked: Blocked): boolean
	local from: vector = Engine.toVector(eye)
	adapt(AimTarget, target)

	-- A cast, since the step's state has fields aimPoints never reads
	local count: number = AntiEsp.aimPoints(from, AimTarget :: any, Ends)
	local open: boolean = bodyVisible(from, Ends, count, blocked)

	return open
end

--[[
    One relay tick of an observed viewer: each enemy player within
    relevancy it isn't sent tested on both sets from its cleared eye and
    tracked into the episodes found. For a real player each enemy's root is
    kept in the tick's stamp and its pair timed, a sent tick taking the
    timing's own body test while a reveal seeks, which no sighting holds.
    On every CHECK-th relay tick its sent set is checked against the relay's
--]]

function Look.look(looking: Looking, watch: Watch, tick: number)
	local viewer: Tread.Character? = watch.character()
	if not viewer then
		return
	end

	local read: boolean, state: any = pcall(viewer.getState, viewer)
	if not read then
		return
	end

	local eye: Vector3 = state.eye
	local root: Vector3 = state.root
	local bodySeen: Sighting = looking.body
	local hullSeen: Sighting = looking.hull
	local blocked: Blocked = looking.blocked
	local found: { Episode } = looking.found

	-- A bot's is nil, so the timing reads and tests nothing for it
	local viewing: Viewing? = watch.viewing
	local stamp: Stamp? = nil
	if viewing then
		stamp = Common.stampOf(looking.timing.ring, tick)
	end

	-- On every CHECK-th relay tick each sent reading is checked against the relay's, the viewer's set counted once
	local checking: boolean = tick % CHECK == 0
	local apart: boolean = false

	for _, target: Tread.Target in looking.targets do
		-- NPCs are always sent and sleepers are G9's; only a character has a player
		local owner: any = (target :: any).player
		if target == viewer or owner == nil then
			continue
		end

		local character: Tread.Character = target :: Tread.Character
		local slot: number, generation: number = lifeOf(character)
		local id: number = slot + generation * SLOT_IDS
		local targetState: Tread.State = character:getState()
		local targetRoot: Vector3 = targetState.root
		local distance: number = (targetRoot - root).Magnitude

		if viewing and stamp then
			stamp.x[id] = targetRoot.X
			stamp.z[id] = targetRoot.Z
		end

		if distance > looking.enter then
			watch.bodies[id] = nil
			watch.hulls[id] = nil

			if viewing then
				viewing.pairs[id] = nil
			end

			continue
		end

		local body: Pair = watch.bodies[id] or Episodes.pair()
		local hull: Pair = watch.hulls[id] or Episodes.pair()
		watch.bodies[id] = body
		watch.hulls[id] = hull

		local sent: boolean = watch.held[slot] == generation
		if checking and sent ~= looking.isSent(watch.key, slot) then
			apart = true
		end

		bodySeen.tick = tick
		bodySeen.sent = sent
		bodySeen.visible = false
		hullSeen.tick = tick
		hullSeen.sent = sent
		hullSeen.visible = false

		if not sent then
			sight(bodySeen, hullSeen, eye, targetState, blocked)
		end

		-- After the sight test, on sent ticks too, so a tick that ends a lenient episode carries its reason
		if Episodes.wantsReason(body, hull, bodySeen, hullSeen) then
			local reason: string = looking.reason(watch.key, slot)
			bodySeen.reason = reason
			hullSeen.reason = reason
		end

		Episodes.track(body, bodySeen, GRACE, found, watch.name, owner.Name, watch.real)
		Episodes.track(hull, hullSeen, GRACE, found, watch.name, owner.Name, watch.real)

		if viewing and stamp then
			-- The exact test's verdict on an unsent tick, or on a sent one the timing's own while a reveal seeks
			local visible: boolean = bodySeen.visible
			if Ticks.seeks(viewing, id, sent) then
				visible = bodyOpen(eye, targetState, blocked)
			end

			local reason: string = looking.reason(watch.key, slot)
			local x: number, z: number = targetRoot.X, targetRoot.Z
			Ticks.timeTick(looking.timing, viewing, stamp, slot, id, sent, visible, reason, x, z, distance)
		end
	end

	if checking then
		looking.checked += 1
		if apart then
			looking.apart += 1
		end
	end
end

return Look
