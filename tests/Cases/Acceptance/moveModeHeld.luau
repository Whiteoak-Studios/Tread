--[[
    No input a client can put in a command changes a body's move mode: in
    Walk, Noclip and Parked alike it keeps the mode the server set through
    every button and each end of the move, look, lean and head offset
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local MODES: { string } = { "Walk", "Noclip", "Parked" }
local BUTTONS: number = 2 ^ 4 -- The combinations of the four buttons a command has
local EVERY_BIT: number = 2 ^ 16 - 1 -- All a wire's u16 of buttons can hold, past the four it has
local ENDS: { number } = { -1, 1 }
local BATCH: number = 4 -- Commands a Move carries, inside the ahead limit
local SETTLE: number = 4 -- Ticks before the first command, for the body to land

-- A wire for every button combination at each end of every other input, with the lean and with the head offset in turn,
-- since a head offset holds the lean at 0. Its move is longer than an honest client's, which the server steps too
local function wires(Command: any, Constants: any): { any }
	local made: { any } = {}

	for combination: number = 0, BUTTONS do
		for _, sign: number in ENDS do
			for _, headed: boolean in { false, true } do
				local wire: any = Command.wire()
				wire.buttons = combination < BUTTONS and combination or EVERY_BIT
				wire.moveX = sign * Constants.MOVE_STEPS
				wire.moveZ = sign * Constants.MOVE_STEPS
				wire.yaw = sign > 0 and Constants.ANGLE_STEPS - 1 or 0
				wire.pitch = sign * Constants.PITCH_LIMIT

				if headed then
					wire.headYaw = sign * Constants.HEAD_STEPS
					wire.headPitch = sign * Constants.HEAD_STEPS
				else
					wire.lean = sign * Constants.LEAN_STEPS
				end

				table.insert(made, wire)
			end
		end
	end

	return made
end

return function (): (boolean, string | nil)
	-- With no game fields a wire holds only Tread's own inputs
	local rig: Rig.Rig = Rig.new(function (shared: any, _: any)
		shared.fields.command = {}
	end)

	local server: any = rig:start()
	local client: any = rig:require(rig.tread.Network.Client)
	local sent: { any } = wires(rig:require(rig.tread.Codec.Command), rig:require(rig.tread.Constants))

	-- What the server sends every tick, which a client that never heard it would queue and warn of
	client.Owner.on(function (_: buffer) end)
	client.Relay.on(function (_: buffer) end)
	client.flush()
	rig:deliver()

	local character: any = server:create(rig.mock.players[1], rig:at(0, 0))
	local mode: string = MODES[1]
	local ran: number = 0
	local strayed: string? = nil

	server:onCommand(function (_: any, _: number, _: any, isStandIn: boolean, state: any)
		if isStandIn then
			return
		end

		ran += 1
		if state.moveMode ~= mode and not strayed then
			strayed = `Command {ran} of a body in {mode}, with buttons {sent[ran].buttons}, left it in {state.moveMode}`
		end
	end)

	rig:tick(SETTLE)
	local tick: number = SETTLE

	for _, set: string in MODES do
		mode = set
		ran = 0
		character:setMode(set)

		for first: number = 1, #sent, BATCH do
			-- Newest first, as a Move carries them
			local batch: { any } = {}
			for index: number = first + BATCH - 1, first, -1 do
				table.insert(batch, sent[index])
			end

			client.Move.fire(tick + BATCH, 0, 0, 0, batch)
			client.flush()
			rig:deliver()
			rig:tick(BATCH)
			tick += BATCH
		end

		if strayed then
			return false, strayed
		elseif ran ~= #sent then
			return false, `The body in {set} stepped {ran} of the {#sent} commands sent, so not every input was tried`
		elseif character:getState().moveMode ~= set then
			return false, `After every command the body in {set} reads {character:getState().moveMode}`
		end
	end

	return true, nil
end
