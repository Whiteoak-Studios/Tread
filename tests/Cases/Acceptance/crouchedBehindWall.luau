--[[
    An enemy moving crouched behind a wall its standing head would clear is
    hidden by anti-ESP and sent as no reveal, record or footstep, while one
    walking behind a taller wall is heard, and it is sent once it stands up
--]]

--!strict
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")

local Volt = require("@volt")

local CLIENT: string = "src/Network/Client.luau"
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local EAST: number = -math.pi / 2 -- A yaw that looks along +X
local SOUTH: number = math.pi -- And along +Z
local FAIL_OPEN: number = 1000 -- Seconds a hidden pair may go untested, so none fails open while the case runs
local SETTLE: number = 6 -- Ticks for the enemies to land and crouch before the viewer comes
local TICKS: number = 30 -- Ticks both move, several of the walker's strides
local RISE: number = 4 -- Ticks for the crouched one to stand up and be tested
local AWAY: number = 16 -- Studs from the viewer each enemy moves at, inside the walk's earshot
local THICKNESS: number = 1
local WIDTH: number = 40 -- A wall's, past every ray to the enemy behind it
local TALL: number = 40 -- What no ray clears

-- An enemy with its own client side of Tread's scope, and the one wire it sends each tick
type Enemy = {
	network: any,
	character: any,
	wire: any,
}

-- How high the highest aim point of a posture's list puts its ray over the floor halfway from the eye to the target
local function halfway(points: { any }, eye: number): number
	local top: number = 0
	for _, point: any in points do
		top = math.max(top, point.up)
	end

	return (eye + top) / 2
end

return function (): (boolean, string | nil)
	-- With no game fields a wire holds only Tread's own inputs, and with no changes every record goes whole
	local rig: Rig.Rig = Rig.new(function (shared: any, settings: any)
		shared.fields.command = {}
		settings.antiEsp.failOpen = FAIL_OPEN
		settings.relay = { changes = false }
	end)

	local server: any = rig:start()
	local AntiEsp: any = rig:require(rig.tread.Server.AntiEsp)
	local Command: any = rig:require(rig.tread.Codec.Command)
	local Relay: any = rig:require(rig.tread.Server.Relay)
	local Tread: any = rig:require(rig.tread)
	local layout: any = rig:require(rig.tread.Codec.Fields).compile(rig.shared.fields)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }

	-- A bot's character moving ahead along a yaw, its client side the generated module on the bot's own transport
	local function enemy(name: string, x: number, z: number, yaw: number, crouched: boolean): Enemy
		local key: any = rig.mock:addBot(name)
		local transport: any = rig.mock:connectBot(key)
		local network: any = Environment.load(CLIENT, {
			[VOLT] = {
				start = function (schema: any): any
					return Volt.start(schema, transport)
				end,
			},
		})
		network.Owner.on(function (_: buffer) end)
		network.Relay.on(function (_: buffer) end)
		network.flush()

		local command: any = Command.new()
		command.forward = 1
		command.yaw = yaw
		command.crouch = crouched
		local wire: any = Command.wire()
		Command.write(command, wire, layout, limits)

		return { network = network, character = server:create(key, rig:at(x, z)), wire = wire }
	end

	local croucher: Enemy = enemy("Croucher", -AWAY, -6, SOUTH, true)
	local walker: Enemy = enemy("Walker", -6, AWAY, EAST, false)
	local slot: number = croucher.character._slot
	rig:deliver()

	-- The croucher's wall stands halfway between its crouched and its standing head's rays, and none clears the walker's
	local aim: any = rig.settings.antiEsp.aim
	local eye: number = rig.shared.step.eyeStanding
	local height: number = (halfway(aim.Crouch, eye) + halfway(aim.Stand, eye)) / 2
	rig:wall(vector.create(-AWAY / 2, rig.floor + height / 2, 0), vector.create(THICKNESS, height, WIDTH))
	rig:wall(vector.create(0, rig.floor + TALL / 2, AWAY / 2), vector.create(WIDTH, TALL, THICKNESS))

	-- Runs ticks on each enemy's wire, sent ahead of the tick it is numbered for
	local ran: number = 0
	local function move(count: number)
		for _ = 1, count do
			ran += 1
			for _, mover: Enemy in { croucher, walker } do
				mover.network.Move.fire(ran, 0, 0, 0, { mover.wire })
				mover.network.flush()
			end

			rig:deliver()
			rig:tick(1)
			rig:deliver()
		end
	end

	move(SETTLE)
	local from: any = croucher.character:getState()
	if from.posture ~= "Crouch" or not from.grounded then
		return false,
			`The enemy behind the low wall was {from.posture} before the viewer came, not crouched on the floor`
	end

	-- The viewer comes once the enemy is down, so it never had a standing one to see
	local start: any = from.root
	local client: any = rig:require(rig.tread.Network.Client)
	local viewer: any = rig.mock.players[1]
	local blocks: { any } = {}
	client.Owner.on(function (_: buffer) end)
	client.Relay.on(function (data: buffer)
		local block: any = Tread.decode(Tread.CODEC_VERSION, "relay", data)
		table.insert(blocks, block)
	end)
	client.flush()
	rig:deliver()
	server:create(viewer, rig:at(0, 0))

	-- The first run asks of the pair, which the next tick's slice tests
	move(1)

	for tick: number = 1, TICKS do
		move(1)

		local reason: string = AntiEsp.reason(viewer, slot)
		if reason ~= "Hidden" then
			return false, `After {tick} ticks anti-ESP gave the crouched enemy {reason}, not Hidden`
		elseif Relay.isSent(viewer, slot) then
			return false, `After {tick} ticks the viewer was sent the crouched enemy, which anti-ESP gave {reason}`
		end
	end

	local moved: number = (croucher.character:getState().root - start).Magnitude
	local stride: number = rig.settings.footsteps.stride.walk
	if croucher.character:getState().posture ~= "Crouch" or moved <= stride then
		return false, `The crouched enemy covered {moved} studs, no walking stride of {stride} to have been silent for`
	end

	local heard: number = 0
	for _, block: any in blocks do
		for _, list: { any } in { block.reveals, block.looks, block.records } do
			for _, entry: any in list do
				if entry.slot == slot then
					return false, "The viewer was sent the crouched enemy behind the wall"
				end
			end
		end

		-- An entry names no player, so each is told apart by which wall it fell behind
		for _, step: any in block.footsteps do
			if step.at.Z < AWAY / 2 then
				return false, `The viewer heard the crouched enemy step at {step.at}`
			end

			heard += 1
		end
	end

	if heard == 0 then
		return false, "The walking enemy was never heard, so the crouched one's silence proves nothing"
	end

	-- Its standing head clears the same wall
	croucher.wire.buttons = 0
	move(RISE)
	if not Relay.isSent(viewer, slot) then
		return false, `Standing up behind a wall {height} studs high the enemy was still not sent`
	end

	return true, nil
end
