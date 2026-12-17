--[[
    A bullet in flight on the shooter's own view: each segment flown as the
    server's fixture flies it and tested against the drawn targets, and
    what it struck, or its miss, reported to the dev server
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Network = require(ReplicatedStorage.Shared.Network.Client)

local Ballistics = require(ReplicatedStorage.Shared.Dev.Ballistics)
local Store = require(script.Parent.Store)
local Targets = require(script.Parent.Targets)

local SEQUENCES: number = require(ReplicatedStorage.Shared.Dev.BallisticsConfig).sequences

type Weapon = Ballistics.Weapon

-- A bullet in flight on the shooter's own view, its values its own, since Tread reads a command's fields back
export type Flight = {
	counter: number, -- The run's counter when it was fired
	position: Vector3, -- Where its next segment starts
	direction: Vector3,
	weapon: Weapon?, -- nil for a slot with no fixture weapon, which misses at once as the server's does
	flown: number, -- Studs it has flown
	due: number, -- The render time its next segment is tested at, relay ticks
}

local strike: (from: Vector3, to: Vector3, posedAt: number, due: number) -> number? = Targets.strike

local Bullets = {}

-- Tells the dev server what a resolved bullet struck on this view, nil for a miss
local function report(flight: Flight, slot: number?)
	Network.shot.fire(flight.counter % SEQUENCES, slot)
end

--[[
    Flies a bullet's next segment as the server's fixture does, tested
    against the targets posed at a render time, and gives whether it
    resolved: on a strike, at the end of its range, or at once from a slot
    with no weapon, each reported
--]]

function Bullets.advance(flight: Flight, posedAt: number): boolean
	local weapon: Weapon? = flight.weapon
	if not weapon then
		report(flight, nil)

		return true
	end

	local travel: number = math.min(weapon.speed / Store.simulationRate, weapon.range - flight.flown)
	local from: Vector3 = flight.position
	local to: Vector3 = from + flight.direction * travel
	flight.position = to
	flight.flown += travel

	local slot: number? = strike(from, to, posedAt, flight.due)
	flight.due += Store.relayRate / Store.simulationRate

	if slot ~= nil then
		report(flight, slot)

		return true
	elseif flight.flown >= weapon.range then
		report(flight, nil)

		return true
	end

	return false
end

return Bullets
