--[[
    character:getQueued counts the player's commands waiting for later ticks:
    each tick takes its own off, a teleport's landing leaves none, the count
    runs on once the player leaves, and an ended character is refused
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local DELAY: number = 100 -- Milliseconds of interpolation delay each Move reports
local PLAYER_X: number = -28 -- Where each body is built, clear of the fixture's obstacles, as the botsAgree case does
local BOT_X: number = -20
local START_Z: number = 10
local MEMBER: string = "character:getQueued" -- What the refusal names

-- Commands 2, 3, 5 and 6, sent after tick 1: ticks 2 and 3 each run one, and tick 4 runs a stand-in, since none waits
-- for it, where a count of the ticks up to the newest command would read 4, 3 and 2
local EXPECTED: { number } = { 3, 2, 2 }

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local tread: any = rig.tread
	local Characters: any = rig:require(tread.Server.Characters)
	local Command: any = rig:require(tread.Codec.Command)
	local Fields: any = rig:require(tread.Codec.Fields)
	local Move: any = rig:require(tread.Codec.Move)

	local client: any = rig:require(tread.Network.Client)
	local key: any = rig.mock.players[1]
	local layout: any = Fields.compile(rig.shared.fields)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local move: any = Move.new()

	-- Sends one Move of the two commands up to newest, and carries it to the server for its next tick
	local function send(newest: number)
		local commands: { any } = {}
		for number: number = newest, newest - 1, -1 do
			local command: any = Command.new()
			command.number = number
			command.fields = { slot = 0, shots = {} }
			table.insert(commands, command)
		end

		Move.encode(move, commands, #commands, 0, 0, DELAY, layout, limits)
		client.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
		client.flush()
		rig:deliver()
	end

	client.Owner.on(function (_: buffer) end)
	client.flush()
	rig:deliver()

	local character: any = server:create(key, rig:at(PLAYER_X, START_Z))
	local bot: any = server:create(rig.mock:addBot("Bot"), rig:at(BOT_X, START_Z))

	-- The server files no command before its first tick
	rig:tick(1)
	if character:getQueued() ~= 0 then
		return false, `{character:getQueued()} commands wait before the player sent any`
	end

	send(3)
	send(6)

	for index: number, expected: number in EXPECTED do
		rig:tick(1)

		local queued: number = character:getQueued()
		if queued ~= expected then
			return false, `{queued} commands wait after tick {index + 1}, not {expected}`
		elseif bot:getQueued() ~= 0 then
			return false, `{bot:getQueued()} commands wait for a bot that sent none`
		end
	end

	-- The call itself drops nothing, and tick 5's landing drops commands 5 and 6 before its step takes one
	character:teleport(rig:at(-10, 5))
	if character:getQueued() ~= 2 then
		return false, `{character:getQueued()} commands wait once a teleport is called and not landed, not 2`
	end

	rig:tick(1)
	if character:getQueued() ~= 0 then
		return false, `{character:getQueued()} commands wait after a teleport's landing`
	end

	-- Commands 7 and 8 are filed on tick 6, and tick 7 runs the first with the player gone
	send(8)
	rig:tick(1)
	if character:getQueued() ~= 2 then
		return false, `{character:getQueued()} commands wait after tick 6, not 2`
	end

	Characters.leave(key)
	rig:tick(1)
	if character:getQueued() ~= 1 then
		return false, `{character:getQueued()} commands wait a tick after the player left, not 1`
	end

	character:destroy()
	local ran: boolean, refusal: any = pcall(character.getQueued, character)
	if ran then
		return false, "getQueued ran on a character that was destroyed"
	elseif not string.find(tostring(refusal), MEMBER, 1, true) then
		return false, `The refusal doesn't name {MEMBER}: {refusal}`
	end

	return true, nil
end
