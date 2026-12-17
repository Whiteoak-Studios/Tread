--[[
    What a game asks of the bodies: every live handle, the players and NPCs
    near a point, whether a box overlaps a hull, a target's hit shapes at a
    render time, and how many characters live and NPCs wake
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Config = require(script.Parent.Parent.Parent.Config)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Guards = require(script.Parent.Guards)
local Handles = require(script.Parent.Handles)
local History = require(script.Parent.Parent.History)
local Hulls = require(script.Parent.Parent.Parent.Step.Hulls)
local Platforms = require(script.Parent.Parent.Parent.Step.Platforms)
local Range = require(script.Parent.Parent.Range)
local Sleepers = require(script.Parent.Parent.Sleepers)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Parent.Types)

type NpcSelf = CharacterTypes.Npc
type Posture = State.Posture
type Sample = Types.Sample
type Self = Types.Character
type Setup = CharacterTypes.Setup
type Shape = Config.Shape
type SleeperSelf = Types.Sleeper
type Target = CharacterTypes.Target

local NpcHandles: { [number]: NpcSelf } = Store.npcHandles
local Sleeper = Handles.sleeper

local PublicSamples: { [number]: { [Posture]: Sample } } = {} -- Each slot's public samples, made at its first read

local Queries = {}

--[[
    Every live character, NPC and sleeper, in that order, each in slot
    order, in a list of its own
--]]

function Queries.getAll(): { Target }
	local all: { Target } = {}

	for _, character: Self in Store.characterList do
		if character._live then
			table.insert(all, character)
		end
	end

	for _, npc: NpcSelf in Store.npcList do
		if npc._live then
			table.insert(all, npc)
		end
	end

	for _, sleeper: SleeperSelf in Store.sleeperList do
		if sleeper._live then
			table.insert(all, sleeper)
		end
	end

	return all
end

--[[
    The names of the players and bots whose characters stand within range
    of a point, the edge included
--]]

function Queries.near(at: Vector3, range: number): { string }
	Guards.expect(at, "Vector3", "server:near", "the point")

	return Range.near(Engine.toVector(at), range)
end

--[[
    The NPCs within range of a point, the edge included
--]]

function Queries.npcsNear(at: Vector3, range: number): { NpcSelf }
	Guards.expect(at, "Vector3", "server:npcsNear", "the point")

	local found: { NpcSelf } = {}
	for _, slot: number in Range.npcsNear(Engine.toVector(at), range) do
		local npc: NpcSelf? = NpcHandles[slot]
		if npc then
			table.insert(found, npc)
		end
	end

	return found
end

--[[
    Whether a box, its CFrame turned however the game's piece is, overlaps
    the hull of any live character or NPC that walks
--]]

function Queries.overlaps(cframe: CFrame, size: Vector3): boolean
	local setup: Setup = Guards.running("server:overlaps")
	Guards.expect(cframe, "CFrame", "server:overlaps", "the box's CFrame")
	Guards.expect(size, "Vector3", "server:overlaps", "the box's size")

	-- A game's call may come from inside a step, whose body is filed again only once the step ends
	Hulls.refresh(setup.world)

	return Hulls.overlaps(Engine.box(cframe, size), setup.world)
end

-- A capsule of the history's moved by an offset and crossed onto Vector3, into the public sample's own
local function cross(from: History.Shape, offset: vector, into: Shape)
	into.from = Engine.toVector3(from.from + offset)
	into.to = Engine.toVector3(from.to + offset)
	into.radius = from.radius
end

-- The public sample of a slot's posture, made at its first read with a capsule for each of the posture's zones
local function samplesOf(slot: number, sample: History.Sample): Sample
	local kept: { [Posture]: Sample } = PublicSamples[slot] or {}
	PublicSamples[slot] = kept

	local made: Sample? = kept[sample.posture]
	if made then
		return made
	end

	local zones: { [string]: Shape } = {}
	for name: string in sample.zones do
		zones[name] = { from = Vector3.zero, to = Vector3.zero, radius = 0 }
	end

	local public: Sample = {
		epoch = 0,
		position = Vector3.zero,
		yaw = 0,
		posture = sample.posture,
		body = { from = Vector3.zero, to = Vector3.zero, radius = 0 },
		zones = zones,
	}
	kept[sample.posture] = public

	return public
end

--[[
    A target's history read at a render time in relay ticks, its hit shapes
    placed, crossed onto Vector3, or nil for a time the history no longer
    holds, one spent in Noclip or Parked, or a target ended. A sleeper
    answers with its lying shapes, along its fall after a move, and a rider
    is placed on its platform as the platform stood at the command time, or
    at the render time with none. The sample is the slot's own table for
    its posture, which its next read rewrites

    @ commandTime | the shot's simulation tick, unwrapped, with its fraction
--]]

function Queries.sampleAt(target: Target, renderTime: number, commandTime: number?): Sample?
	local setup: Setup = Guards.running("server:sampleAt")

	local slot: number = Handles.slotOf(target, "server:sampleAt")
	if not target._live then
		return nil
	end

	local sample: History.Sample?
	if getmetatable(target :: any) == Sleeper then
		sample = Sleepers.sampleAt(slot, renderTime)
	else
		sample = History.sampleAt(slot, renderTime)
	end

	if not sample then
		return nil
	end

	-- A rider's sample is in its platform's frame, which a shot met where the shooter's copy of it stood
	local offset: vector = vector.zero
	if sample.platform ~= 0 then
		local tick: number = commandTime or renderTime * setup.simulationRate / setup.relayRate
		local platformAt: vector? = Platforms.at(setup.world, sample.platform, tick)
		if not platformAt then
			return nil
		end

		offset = platformAt
	end

	local public: Sample = samplesOf(slot, sample)
	public.epoch = sample.epoch
	public.position = Engine.toVector3(sample.position + offset)
	public.yaw = sample.yaw
	cross(sample.body, offset, public.body)

	for name: string, shape: History.Shape in sample.zones do
		cross(shape, offset, public.zones[name])
	end

	return public
end

--[[
    How many live characters there are, and how many NPCs are awake, which
    stats reads
--]]

function Queries.counts(): (number, number)
	local players: number = 0
	for _, character: Self in Store.characterList do
		if character._live then
			players += 1
		end
	end

	local awake: number = 0
	for _, npc: NpcSelf in Store.npcList do
		if npc._live and npc._inner:isAwake() then
			awake += 1
		end
	end

	return players, awake
end

return Queries
