--[[
    The dev map sits in the viewer record's height window. A character
    falling out the bottom goes back to the spawn its server gave it.
    Games using Tread own their own fall and respawn policy.
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)
local Constants = require(Packages.Tread.Constants)
local State = require(Packages.Tread.Step.State)

type Home = {
	at: CFrame,
	state: State.State,
	waiting: number,
}

-- The character owns its entry. A leave, respawn or fleet clear never transfers a destination to a reused slot.
local Homes: { [Tread.Character]: Home } = setmetatable({}, { __mode = "k" })

local Recovery = {}

-- A successful player spawn or fleet build supplies the destination and its live state, read without eye casts.
function Recovery.track(character: Tread.Character, at: CFrame, state: State.State)
	if at.Position.Y > Constants.HEIGHT_MIN then
		Homes[character] = { at = at, state = state, waiting = 0 }
	end
end

-- Replacing the pending teleport every tick would restart its prestream timeout forever.
function Recovery.check(character: Tread.Character, timeoutTicks: number)
	local home: Home? = Homes[character]
	if not home then
		return
	end

	local state: State.State = home.state
	if state.position.y >= Constants.HEIGHT_MIN then
		home.waiting = 0
	elseif home.waiting > 0 then
		home.waiting -= 1
	elseif state.moveMode == "Walk" and state.mode == "Air" and state.velocity.y <= 0 then
		character:teleport(home.at)
		home.waiting = timeoutTicks
	end
end

return Recovery
