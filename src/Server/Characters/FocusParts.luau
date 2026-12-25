--[[
    Each player's focus part, its ReplicationFocus: given the first time the
    player has a body, moved a share at a time to the body it follows, and
    destroyed when the player leaves
--]]

--!strict
--!native
local CharacterTypes = require(script.Parent.Parent.Config.Types.Characters)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Spectate = require(script.Parent.Parent.Spectate)
local State = require(script.Parent.Parent.Parent.Step.State)
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Parent.Types)

type Key = CharacterTypes.Key
type Self = Types.Character
type Setup = CharacterTypes.Setup
type StepState = State.State

local States: { [number]: StepState } = Store.states
local ByKey: { [Key]: Self } = Store.byKey

-- Each player's focus part, its ReplicationFocus, the share of the parts it moves in, and the share the next one gets
local Focus: { [Player]: Part } = {}
local FocusGroups: { [Player]: number } = {}
local NextGroup: number = 0

local FocusParts = {}

--[[
    Gives a player their focus part, its ReplicationFocus, the first time
    they have a body, kept until they leave
--]]

function FocusParts.give(player: Player, position: vector, setup: Setup)
	if Focus[player] then
		return
	end

	local part: Part = Instance.new("Part")
	part.Name = player.Name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Position = Engine.toVector3(position)
	part.Parent = setup.focusHolder

	player.ReplicationFocus = part
	Focus[player] = part
	FocusGroups[player] = NextGroup
	NextGroup = (NextGroup + 1) % setup.focusGroups
end

--[[
    The slow pass behind each player's focus part: the parts of every share
    whose turn came on a relay tick since the relay's last run, at since,
    move to their player's body, or while the player spectates to the
    target's, and a player with no body to follow keeps the place it was
    last given
--]]

function FocusParts.move(relayTick: number, since: number, groups: number)
	-- A share's turn comes on each relay tick equal to it modulo groups: here those after since up to this one
	local turns: number = math.min(relayTick - since, groups)

	for player: Player, part: Part in Focus do
		if (relayTick - FocusGroups[player]) % groups >= turns then
			continue
		end

		local followed: Key = player
		local target: Key? = Spectate.targetOf(player)
		if target ~= nil then
			followed = target
		end

		local character: Self? = ByKey[followed]
		if character and character._live and not Store.rejected[character._slot] then
			part.Position = Engine.toVector3(States[character._slot].position)
		end
	end
end

--[[
    A player or bot left Tread's Volt scope: a player's focus part goes, and
    a bot has none
--]]

function FocusParts.leave(key: Key)
	if typeof(key) == "Instance" then
		local player: Player = key :: Player
		local part: Part? = Focus[player]
		Focus[player] = nil
		FocusGroups[player] = nil

		if part then
			part:Destroy()
		end
	end
end

return FocusParts
