--[[
    The checks the Characters files run on a call: that the server started,
    that a handle is still live, and that what a game hands in is of the
    type and inside the range a member takes, each erroring from the call
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Parent.Types)

local PLAY_BOUND: number = Constants.PLAY_BOUND

type Character = Types.Character
type Key = CharacterTypes.Key
type Setup = CharacterTypes.Setup

local ByKey: { [Key]: Character } = Store.byKey

local Guards = {}

--[[
    The server's setup, erroring from the caller of the member named before
    start has run
--]]

function Guards.running(member: string): Setup
	local setup: Setup? = Store.running
	if not setup then
		error(`{member} ran before the server started`, 3)
	end

	return setup
end

--[[
    Errors from the caller of the member named when the handle has ended:
    died, slept, woke or been destroyed
--]]

function Guards.live(handle: { _live: boolean }, member: string)
	if not handle._live then
		error(`{member} ran on a handle that has ended`, 3)
	end
end

--[[
    Names a player or bot in a refusal, and anything else by its type
--]]

local function nameOf(key: any): string
	if (typeof(key) == "Instance" or type(key) == "table") and type(key.Name) == "string" then
		return key.Name
	end

	return `a {typeof(key)}`
end
Guards.nameOf = nameOf

--[[
    Errors from the caller of the member named when a value is no type a
    member takes
--]]

function Guards.expect(value: any, kind: string, member: string, what: string)
	if typeof(value) ~= kind then
		error(`{member} takes {what} as a {kind}, not a {typeof(value)}`, 3)
	end
end

--[[
    A CFrame's position on the step's vector and its look's facing, the
    step's yaw, erroring from the caller of the member named unless it is a
    CFrame whose position is finite inside the play bound and whose look is
    finite

    @ what | how the refusal names the CFrame, such as where to build the character
--]]

function Guards.placeOf(at: CFrame, member: string, what: string): (vector, number)
	if typeof(at) ~= "CFrame" then
		error(`{member} takes {what} as a CFrame, not a {typeof(at)}`, 3)
	end

	local position: vector = Engine.toVector(at.Position)
	if not (math.abs(position.x) <= PLAY_BOUND and math.abs(position.z) <= PLAY_BOUND and Math.finite(position.y)) then
		error(`{member} takes a finite position inside the {PLAY_BOUND}-stud play bound, not {at.Position}`, 3)
	end

	local look: Vector3 = at.LookVector
	local facing: number = math.atan2(-look.X, -look.Z)

	-- NaN is the one number that differs from itself
	if facing ~= facing then
		error(`{member} takes a CFrame whose look is finite, not {look}`, 3)
	end

	return position, facing
end

--[[
    A death's push as a unit vector, zero for none, erroring from the caller
    of the member named on anything else
--]]

function Guards.pushOf(push: Vector3?, member: string): vector
	if push == nil then
		return vector.zero
	elseif typeof(push) ~= "Vector3" then
		error(`{member} takes the attack's direction as a Vector3 or nil, not a {typeof(push)}`, 3)
	end

	local direction: vector = Engine.toVector(push)
	local length: number = vector.magnitude(direction)
	if not (length < math.huge) then
		error(`{member} takes a finite direction for the attack, not {push}`, 3)
	elseif length == 0 then
		return vector.zero
	end

	return direction / length
end

--[[
    The Player a character is for, nil for one of Volt's bots, erroring from
    the caller of the member named on anything else, on a bot when the
    server settings give no bots.rtt, and on a key that has a character
--]]

function Guards.ownerOf(key: Key, member: string, setup: Setup): Player?
	if typeof(key) == "Instance" then
		if not key:IsA("Player") then
			error(`{member} takes a Player or one of Volt's bots, not the {key.ClassName} {key:GetFullName()}`, 3)
		elseif ByKey[key] ~= nil then
			error(`{nameOf(key)} already has a character`, 3)
		end

		return key
	elseif type(key) ~= "table" or type(key.Name) ~= "string" then
		error(`{member} takes a Player or one of Volt's bots, not {nameOf(key)}`, 3)
	elseif not setup.bots then
		error(`The bot {key.Name} needs a server whose settings give bots.rtt`, 3)
	elseif ByKey[key] ~= nil then
		error(`{nameOf(key)} already has a character`, 3)
	end

	return nil
end

return Guards
