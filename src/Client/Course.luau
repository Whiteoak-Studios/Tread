--[[
    The world the owner's prediction steps through: a platform's calls and
    a gravity change as the server sends them, and the ladders and moving
    platforms a game registers
--]]

--!strict
local Course = {}

local ClientPlatforms = require(script.Parent.Platforms)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Platforms = require(script.Parent.Parent.Step.Platforms)
local State = require(script.Parent.Parent.Step.State)
local World = require(script.Parent.Parent.Step.World)

local CALLS_KEPT: number = 2 -- A platform's calls its path runs from, the latest and the one before

type Platform = State.Platform
type Self = ClientTypes.Client
type World = State.World

--[[
    Takes a platform's call as Volt's Platform sends it, applied at once to
    a platform registered now, and kept with the call before it, as the
    step keeps them, for one the game registers later or again

    @ tick | the press's simulation tick, unwrapped from the server's start
--]]

function Course._call(self: Self, id: number, tick: number)
	if self._refused then
		return
	end

	local calls: { number } = self._calls[id] or {}
	self._calls[id] = calls
	if table.find(calls, tick) then
		return
	end

	table.insert(calls, tick)
	table.sort(calls)
	if #calls > CALLS_KEPT then
		table.remove(calls, 1)
	end

	local world: World = self._world
	if world.platforms[id] ~= nil then
		Platforms.call(world, id, tick)
	end
end

--[[
    Takes a gravity change as Volt's Gravity sends it, applied at once: the
    owner's prediction and replays step its tick and later under it, and
    every sleeper's fall is drawn under it from its tick. A body in the air
    at the change gets one correction from the server's next state

    @ tick | the simulation tick it applies from, unwrapped from the server's start
--]]

function Course._gravity(self: Self, gravity: number, tick: number)
	if self._refused then
		return
	end

	World.setGravity(self._world, gravity, tick)
end

--- Registers a ladder for the owner's prediction, as the server registers
--- the same one.
--- @method addLadder
--- @within Client
--- @param cframe CFrame -- The ladder's box, turned as it stands
--- @param size Vector3 -- Its full size along that CFrame's axes
--- @return () -> () -- The closure that removes it

function Course.addLadder(self: Self, cframe: CFrame, size: Vector3): () -> ()
	if typeof(cframe) ~= "CFrame" or typeof(size) ~= "Vector3" then
		error(`client:addLadder takes a CFrame and a Vector3, not a {typeof(cframe)} and a {typeof(size)}`, 2)
	end

	return World.addLadder(self._world, cframe, size)
end

--- Registers a moving platform for the owner's prediction and this
--- screen, as the server registers the same one: its boxes join the casts
--- prediction steps against where its path puts them, every call already
--- heard for its id applies, and its model, if it has one, moves each
--- frame to where its path puts it at the tick the owner's body is drawn
--- at. It refuses what the server's refuses, and a model part with
--- CanCollide on.
--- @method addPlatform
--- @within Client
--- @param platform Platform -- Its id, its boxes in its own space, its path and its model
--- @return () -> () -- The closure that removes it

function Course.addPlatform(self: Self, platform: Platform): () -> ()
	local world: World = self._world
	local remove: () -> () = ClientPlatforms.add(world, platform)
	local id: number = platform.id
	self._platforms[id] = platform

	local calls: { number }? = self._calls[id]
	if calls then
		for _, tick: number in calls do
			Platforms.call(world, id, tick)
		end
	end

	-- Cleanup
	return function ()
		remove()

		if self._platforms[id] == platform then
			self._platforms[id] = nil
		end
	end
end

return Course
