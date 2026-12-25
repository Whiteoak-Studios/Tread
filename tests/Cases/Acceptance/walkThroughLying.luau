--[[
    On a started server a player walks through a sleeper and a dead body as
    over bare floor, tick for tick, and server:overlaps finds no hull over
    either of them and one over a standing player
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Rig = require("../../Fixtures/Server/Rig")

local SETTLE: number = 10 -- Ticks a body built over the floor takes to stand on it
local TICKS: number = 60 -- Ticks walked, past both lying bodies
local LANE: number = -20 -- The X of the walk that meets them, clear of the fixture's parts all along Z
local BARE: number = -12 -- And of the same walk over bare floor beside it, more than a hull away
local START: number = 20 -- The Z both walks start at, along -Z
local SLEEPER: number = 12 -- The Z each lies at
local BODY: number = 4

return function (): (boolean, string | nil)
	local walkers: { [any]: boolean } = {}

	-- A bot sends no commands of its own, so the hook walks each one named
	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.beforeCommand = function (character: any, command: any)
			command.forward = walkers[character] and 1 or 0
		end
	end)

	local server: any = rig:start()
	local step: any = rig.shared.step
	local size: any = roblox.Vector3.new(2 * step.radius, step.standing, 2 * step.radius)

	-- Whether anything's hull reaches into the box a standing hull would fill at x and z
	local function overlapped(x: number, z: number): boolean
		return server:overlaps(roblox.CFrame.new(x, rig.floor + step.standing / 2, z), size)
	end

	-- The game destroys a character after its sleep and its death alike
	local sleepy: any = server:create(rig.mock:addBot("Sleepy"), rig:at(LANE, SLEEPER))
	local victim: any = server:create(rig.mock:addBot("Victim"), rig:at(LANE, BODY))
	rig:tick(SETTLE)

	local sleeper: any = sleepy:sleep()
	if not sleeper then
		return false, "The sleep made no sleeper"
	end

	sleepy:destroy()
	local body: any = victim:die(nil)
	victim:destroy()

	local through: any = server:create(rig.mock:addBot("Through"), rig:at(LANE, START))
	local beside: any = server:create(rig.mock:addBot("Beside"), rig:at(BARE, START))
	rig:tick(SETTLE)
	walkers[through], walkers[beside] = true, true

	for tick: number = 1, TICKS do
		rig:tick(1)

		local met: any = through:getState().root
		local bare: any = beside:getState().root
		if met.X ~= LANE or bare.X ~= BARE or met.Y ~= bare.Y or met.Z ~= bare.Z then
			return false, `On tick {tick} the walk over the lying bodies stood at {met}, and over bare floor at {bare}`
		end
	end

	-- Where the server has each lying, on the floor the walk ran along
	local ending: any = through:getState().root
	local states: any = rig:require(rig.tread.Server.Characters.Store).states
	local asleep: vector = states[sleeper._slot].position
	local dead: vector = states[body._slot].position

	if asleep ~= vector.create(LANE, ending.Y, SLEEPER) or dead ~= vector.create(LANE, ending.Y, BODY) then
		return false, `The sleeper lay at {asleep} and the body at {dead}, off the walk's way, so this proves nothing`
	elseif ending.Z > BODY - 2 * step.radius then
		return false, `The walk ended at {ending.Z}, short of passing the body at {BODY}`
	elseif overlapped(LANE, SLEEPER) then
		return false, "server:overlaps found a hull over the sleeper"
	elseif overlapped(LANE, BODY) then
		return false, "server:overlaps found a hull over the body"
	elseif not overlapped(LANE, ending.Z) then
		return false, "server:overlaps found no hull over the standing player"
	end

	return true, nil
end
