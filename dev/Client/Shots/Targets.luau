--[[
    The shooter's own view's hit test: each drawn character posed at the
    render time on screen and moved back to a segment's time, its hit
    shapes placed at its aim pitch and crossed to Vector3
--]]

--!strict
--!native
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Ballistics = require(ReplicatedStorage.Shared.Dev.Ballistics)
local Placement = require(script.Parent.Placement)
local State = require(Packages.Tread.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Config.Types.Shots)

-- Requiring it finds the module Tread's client already started, as the hitboxes do
local Interpolate = require(Packages.Tread.Client.Interpolate)

type Crossed = Types.Crossed
type Slot = Tread.Slot

local Spawned: { [number]: Slot } = Store.spawned

local Pose: State.State = Store.pose

local placed: (slot: Slot, feet: vector, pitch: number) -> Crossed = Placement.placed

local Targets = {}

--[[
    The shooter's view's hit test on its own: the slot of the nearest zone
    a segment meets among the drawn characters, or nil for a miss. Each is
    posed at the render time on screen and moved back along its drawn
    velocity to the segment's time, the shooter's own slot and every body
    left out, as the server's history holds no body

    @ posedAt | the render time the targets are posed at, relay ticks
    @ due | the segment's render time, relay ticks, at or before posedAt
--]]

function Targets.strike(from: Vector3, to: Vector3, posedAt: number, due: number): number?
	local move: Vector3 = to - from
	local length: number = move.Magnitude
	if length == 0 then
		return nil
	end

	local unit: Vector3 = move / length
	local back: number = (posedAt - due) / Store.relayRate -- Seconds
	local nearest: number? = nil
	local nearestDistance: number = math.huge

	for id: number, slot: Slot in Spawned do
		if slot.player == Player or slot.kind == "Body" then
			continue
		end

		local shown: boolean, pitch: number = Interpolate.pose(id, Pose)
		if not shown then
			continue
		end

		-- Whiteoak TODO: a rider is drawn on its platform's copy, which this view doesn't place it on, so a rider is
		-- left out; placing it as the hitboxes do brings it in once a G7 case stands a target on a platform
		if Pose.platform ~= 0 then
			continue
		end

		-- Whiteoak TODO: only the feet move back along the drawn velocity, and the facing, lean and aim pitch stay as
		-- drawn at posedAt; easing them back between the two records drawn between closes it if G7 shows turning
		-- targets miss
		local crossing: Crossed = placed(slot, Pose.position - Pose.velocity * back, pitch)
		local zone: string?, distance: number = Ballistics.zone(from, unit, length, crossing.body, crossing.zones)

		if zone and distance < nearestDistance then
			nearest = id
			nearestDistance = distance
		end
	end

	return nearest
end

return Targets
