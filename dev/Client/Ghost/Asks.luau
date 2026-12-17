--[[
    The ghosts' ask: the drawn players nearest the camera the server is
    asked to send the ghosts of, asked again only once they change
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages
local Player = Players.LocalPlayer

local Tread = require(Packages.Tread)

local Network = require(ReplicatedStorage.Shared.Network.Client)

local State = require(Packages.Tread.Step.State)

-- Requiring it finds the module Tread's client already started, as the hitboxes do
local Interpolate = require(Packages.Tread.Client.Interpolate)

local GhostConfig = require(script.Parent.Parent.Config).ghost
local Store = require(script.Parent.Store)

local SLOTS: number = GhostConfig.slots
local ASK_EVERY: number = GhostConfig.askEvery

type Slot = Tread.Slot
type StepState = State.State

local AskedAt: number = -math.huge -- The server's clock at the newest ask, an empty one too, which spaces the next
local Rigged: { [number]: Slot } = Store.rigged
local Pose: StepState = Store.pose

-- What the ask reuses
local Candidates: { number } = {}
local Distances: { [number]: number } = {}

local Asks = {}

-- Nearer the camera first, and the lower slot first of two as near
local function nearer(a: number, b: number): boolean
	local first: number = Distances[a]
	local second: number = Distances[b]

	return first < second or (first == second and a < b)
end

--[[
    The slots to ask for, in a new list: each player drawn but the local
    one, posed at the render time and off any platform, nearest the camera
    first, at most SLOTS of them
--]]

local function pick(eye: vector): { number }
	table.clear(Candidates)
	table.clear(Distances)

	for id: number, slot: Slot in Rigged do
		if slot.kind ~= "Player" or slot.player == Player then
			continue
		end

		-- Whiteoak TODO: a rider is drawn on its platform's copy in its platform's space, so it gets no ghost; placing
		-- it as the hitboxes do brings it in once a run reads the split with a player on the elevator
		local shown: boolean = Interpolate.pose(id, Pose)
		if shown and Pose.platform == 0 then
			Distances[id] = vector.magnitude(Pose.position - eye)
			table.insert(Candidates, id)
		end
	end

	table.sort(Candidates, nearer)

	return table.move(Candidates, 1, math.min(#Candidates, SLOTS), 1, {})
end

-- Whether two asks name the same slots, in any order
local function same(a: { number }, b: { number }): boolean
	if #a ~= #b then
		return false
	end

	for _, slot: number in a do
		if not table.find(b, slot) then
			return false
		end
	end

	return true
end

-- Asks the server for the slots given, an empty list for none, and holds them as its ask
function Asks.ask(slots: { number }, now: number)
	Network.ghostAsk.fire(slots)
	Store.asked = slots
	AskedAt = now
end

--[[
    Asks for the slots pick gives once they differ from the ones asked,
    looking at most every ASK_EVERY seconds and never sooner than that
    after the newest ask, so no two asks go closer together than that but
    the switch's own empty one
--]]

function Asks.check(now: number, eye: vector)
	if now - Store.checkedAt < ASK_EVERY or now - AskedAt < ASK_EVERY then
		return
	end

	Store.checkedAt = now

	local slots: { number } = pick(eye)
	if not same(slots, Store.asked) then
		Asks.ask(slots, now)
	end
end

return Asks
