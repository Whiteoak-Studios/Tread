--[[
    A bot's connection is held to the same Move rate as a player's: of four
    Moves each sends in one frame past a burst of 1, three are reported as
    rate against its sender, and only the first one's command runs
--]]

--!strict
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")

local Volt = require("@volt")

local CLIENT: string = "src/Network/Client.luau"
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local MOVES: number = 4 -- Moves each fires in one frame, one packet Volt times once
local SETTLE: number = 2 -- Ticks before them, so each command is filed against a tick that ran
local APART: number = 8 -- Studs between the two bodies

return function (): (boolean, string | nil)
	-- With no game fields a wire at rest is a whole command
	local rig: Rig.Rig = Rig.new(function (shared: any, settings: any)
		shared.fields.command = {}
		settings.rates.move = { perSecond = 1, burst = 1 }
	end)

	local server: any = rig:start()
	local Command: any = rig:require(rig.tread.Codec.Command)
	local playerNetwork: any = rig:require(rig.tread.Network.Client)
	local player: any = rig.mock.players[1]
	local bot: any = rig.mock:addBot("Bot")
	local transport: any = rig.mock:connectBot(bot)
	local botNetwork: any = Environment.load(CLIENT, {
		[VOLT] = {
			start = function (schema: any): any
				return Volt.start(schema, transport)
			end,
		},
	})

	local ran: { [any]: { number } } = { [player] = {}, [bot] = {} }
	server:onCommand(function (character: any, _: number, command: any, isStandIn: boolean, _: any)
		if not isStandIn then
			table.insert(ran[character.player], command.number)
		end
	end)

	server:create(player, rig:at(0, 0))
	server:create(bot, rig:at(APART, 0))

	-- Both handshakes in before the Moves
	playerNetwork.flush()
	botNetwork.flush()
	rig:deliver()
	rig:tick(SETTLE)

	for _, network: any in { playerNetwork, botNetwork } do
		for index: number = 1, MOVES do
			network.Move.fire(SETTLE + index, 0, 0, 0, { Command.wire() })
		end

		network.flush()
	end

	rig:deliver()
	rig:tick(MOVES)

	local senders: { [string]: any } = { player = player, bot = bot }
	for name: string, key: any in senders do
		local rated: { Rig.Heard } = rig:reportedFor("rate", key)
		if #rated ~= MOVES - 1 or type(rated[1].measurement) ~= "string" then
			return false, `The {name}'s {MOVES} Moves at a burst of 1 gave {#rated} rate reports, not {MOVES - 1}`
		end

		local commands: { number } = ran[key]
		if #commands ~= 1 or commands[1] ~= SETTLE + 1 then
			local list: string = table.concat(commands, ", ")
			return false, `The {name}'s body ran commands {list} of its {MOVES} Moves, not {SETTLE + 1} alone`
		end
	end

	return true, nil
end
