--[[
    A Player's landing sends that Player one Teleported with the facing the
    teleport set, in OwnerState's steps, while its OwnerState still carries
    the old look; a bot's, a replaced one's and a departed Player's send none
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Pings = require("../../Fixtures/Connections/Ping")
local Rig = require("../../Fixtures/Server/Rig")

local PING: number = 0.1 -- Seconds the engine reports for the Player
local TICKS: number = 4 -- Ticks the Player walks the old look before the first teleport
local DELAY: number = 100 -- Milliseconds of interpolation delay each Move reports
local FACING_AT: number = 20 -- OwnerState's facing, a u16 at byte 20
local PLAYER_X: number = -28 -- Where each body is built, clear of the fixture's obstacles, as the botsAgree case does
local BOT_X: number = -20
local START_Z: number = 10

-- The looks, each a turn about Y from along -Z, and its u16 steps of 65,536 a turn
local OLD: number = math.pi / 4 -- The Player's commands' look, an eighth turn
local OLD_STEPS: number = 8192
local QUARTER: number = math.pi / 2 -- Along -X
local QUARTER_STEPS: number = 16384
local AROUND: number = math.pi -- Along +Z, the teleport a second one replaces
local RIGHT: number = -math.pi / 2 -- Along +X, a quarter turn the other way, wrapping past 0
local RIGHT_STEPS: number = 49152

-- One Teleported the server fired: whom to and the facing's steps
type Sent = { key: any, facing: number }

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		-- With no hook, and Lune's Workspace not streaming, a Player's teleport is ready at once
		settings.prestream = nil
	end)

	local server: any = rig:start()
	local tread: any = rig.tread
	local Characters: any = rig:require(tread.Server.Characters)
	local Command: any = rig:require(tread.Codec.Command)
	local Fields: any = rig:require(tread.Codec.Fields)
	local Move: any = rig:require(tread.Codec.Move)
	local network: any = rig:require(tread.Network.Server)

	-- Every Teleported fired, and each key's newest OwnerState facing, read as the server fires them, since the mock
	-- can't send to a Player instance
	local sent: { Sent } = {}
	network.hooks.beforeSend("Teleported", function (key: any, facing: number): boolean
		table.insert(sent, { key = key, facing = facing })

		return true
	end)

	local facings: { [any]: number } = {}
	network.hooks.beforeSend("Owner", function (key: any, data: buffer): boolean
		facings[key] = buffer.readu16(data, FACING_AT)

		return true
	end)

	local landed: { any } = {}
	server:onTeleported(function (character: any)
		table.insert(landed, character)
	end)

	local player: any = roblox.Instance.new("Player")
	player.Name = "Player"
	Pings[player] = PING

	local character: any = server:create(player, rig:at(PLAYER_X, START_Z))
	local bot: any = server:create(rig.mock:addBot("Bot"), rig:at(BOT_X, START_Z))

	local layout: any = Fields.compile(rig.shared.fields)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local command: any = Command.new()
	command.fields = { slot = 0, shots = {} }
	command.yaw = OLD
	command.number = 1 -- A command is numbered by the tick it runs on, and the first tick runs with none
	local move: any = Move.new()

	-- Ticks, each with the Player's next command, still on the old look, filed before it as Volt's listener would
	local function run(count: number)
		for _ = 1, count do
			command.number += 1
			Move.encode(move, { command }, 1, 0, 0, DELAY, layout, limits)
			Characters.file(player, move.command, move.acknowledged, move.received, move.delay, move.commands)
			rig:tick(1)
		end
	end

	-- The server files no command before its first tick
	rig:tick(1)
	run(TICKS)

	if #sent ~= 0 then
		return false, `{#sent} Teleported went out before any teleport`
	elseif facings[player] ~= OLD_STEPS then
		return false, `The Player's OwnerState faced {facings[player]} steps before the teleport, not {OLD_STEPS}`
	end

	character:teleport(rig:at(-10, 5) * roblox.CFrame.Angles(0, QUARTER, 0))
	run(1)

	local first: Sent? = sent[1]
	if #landed ~= 1 or landed[1] ~= character then
		return false, `The Player's teleport landed {#landed} bodies, not the Player's`
	elseif #sent ~= 1 or not first then
		return false, `The Player's landing fired {#sent} Teleported, not one`
	elseif first.key ~= player then
		return false, `The Player's landing fired its Teleported to {first.key}, not the Player`
	elseif first.facing ~= QUARTER_STEPS then
		return false, `The Player's landing sent {first.facing} steps, not the landed {QUARTER_STEPS}`
	elseif facings[player] ~= OLD_STEPS then
		return false, `The OwnerState after the landing faced {facings[player]} steps, not the old look's {OLD_STEPS}`
	end

	bot:teleport(rig:at(6, 0) * roblox.CFrame.Angles(0, QUARTER, 0))
	run(1)

	if #landed ~= 2 or landed[2] ~= bot then
		return false, "The bot's teleport never landed, so the case proved nothing of it"
	elseif #sent ~= 1 then
		return false, `The bot's landing fired a Teleported, to {sent[#sent].key}`
	end

	-- The second replaces the first before either lands, so only the second's facing goes
	character:teleport(rig:at(-12, 8) * roblox.CFrame.Angles(0, AROUND, 0))
	character:teleport(rig:at(-4, 16) * roblox.CFrame.Angles(0, RIGHT, 0))
	run(1)

	local second: Sent? = sent[2]
	if #landed ~= 3 or #sent ~= 2 or not second then
		return false, `The replaced teleport landed {#landed - 2} times and fired {#sent - 1} Teleported, not once each`
	elseif second.key ~= player or second.facing ~= RIGHT_STEPS then
		return false, `The replacing teleport sent {second.key} {second.facing} steps, not the Player {RIGHT_STEPS}`
	end

	-- A Player who left before the game destroyed the character is sent nothing more
	Characters.leave(player)
	character:teleport(rig:at(PLAYER_X, START_Z) * roblox.CFrame.Angles(0, QUARTER, 0))
	rig:tick(1)

	if #landed ~= 4 then
		return false, "The departed Player's teleport never landed, so the case proved nothing of it"
	elseif #sent ~= 2 then
		return false, "The departed Player's landing fired a Teleported"
	end

	return true, nil
end
