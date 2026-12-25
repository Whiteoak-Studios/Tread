--[[
    The shooter's shared state: the shared table's rates and its hit shapes
    crossed at start, the slots drawn, and the pose each test reads a
    target into
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Shapes = require(Packages.Tread.Step.Shapes)
local State = require(Packages.Tread.Step.State)
local Types = require(script.Parent.Config.Types.Shots)

type Crossed = Types.Crossed
type Placed = Shapes.Placed
type Posture = State.Posture
type Slot = Tread.Slot

local Store = {
	simulationRate = 0, -- Ticks a second, from the shared table at start
	relayRate = 0,

	postures = {} :: { [Posture]: Shapes.Shapes }, -- The shared table's hit shapes, crossed at start
	placings = {} :: { [Posture]: Placed }, -- What each posture's shapes are placed into for the target being tested
	crossings = {} :: { [Posture]: Crossed }, -- Each placing crossed to Vector3
	spawned = {} :: { [number]: Slot }, -- Each slot client:onSpawned named and client:onDespawned hasn't ended
	pose = State.new(), -- A target's drawn state, which each pose rewrites
}

return Store
