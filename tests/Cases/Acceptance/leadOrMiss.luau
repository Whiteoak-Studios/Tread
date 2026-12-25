--[[
    Two Bow shots from one command at a sprinting NPC: the one that leads it
    by the bullet's flight strikes its chest, and the one aimed where the
    chest stood at the fire's render time flies on to its range
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

local TURN: number = 2 * math.pi
local DELAY: number = 150 -- Milliseconds of interpolation delay the shooter's Move reports, inside the rewind's clamp
local MILLISECONDS: number = 1000
local SETTLE: number = 20 -- Ticks for both bodies to land and the shooter's eye to settle
local SPRINT: number = 10 -- Ticks the NPC sprints before the shots, so it crosses at full speed
local BOW: number = 2 -- The fixture weapon's hotbar slot
local LED: number = 1 -- Each shot's sequence
local UNLED: number = 2

-- A shot aimed from the eye at a point, claiming a render tick, its look packed as the dev table packs it
local function shot(sequence: number, eye: any, at: any, renderTick: number, steps: number): { [string]: number }
	local direction: any = (at - eye).Unit

	return {
		sequence = sequence,
		class = 0,
		renderTick = renderTick,
		fraction = 0,
		yaw = math.round(math.atan2(-direction.X, -direction.Z) / TURN * steps) % steps,
		pitch = math.round(math.asin(direction.Y) / TURN * steps),
	}
end

-- The middle of a target's chest capsule at a render time
local function chestAt(server: any, target: any, renderTime: number): any
	local chest: any = server:sampleAt(target, renderTime).zones.chest

	return (chest.from + chest.to) / 2
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Shots: any = dev.require(dev.game:GetService("ServerScriptService").Server.Fixtures.Shots)
	local weapon: any = dev.require(dev.game:GetService("ReplicatedStorage").Shared.Dev.BallisticsConfig).weapons[BOW]

	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.beforeCommand = Shots.queue
	end)

	local server: any = rig:start()
	local Command: any = rig:require(rig.tread.Codec.Command)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local client: any = rig:require(rig.tread.Network.Client)
	local steps: number = rig:require(rig.tread.Constants).ANGLE_STEPS
	Shots.start(server, rig.shared, rig.settings)

	-- Commands' clock stands still, so the shots' command queues for no time however slow the machine
	rig:require(rig.tread.Server.Commands).setClock(function (): number
		return 0
	end)

	client.flush()
	rig:deliver()

	-- The shooter across the floor from the NPC, which sprints along -Z through the line
	local shooter: any = server:create(rig.mock.players[1], rig:at(-36, 7))
	local npc: any = server:createNpc(rig:at(36, 14))
	rig:tick(SETTLE)

	local run: any = Command.new()
	run.forward = 1
	run.sprint = true
	run.fields = { slot = 0, shots = {} }
	npc:command(run)
	rig:tick(SPRINT)

	-- Each tick of the flight is tested this many relay ticks behind it, the round trip and the interpolation delay
	local rewound: number = (rig.settings.bots.rtt + DELAY / MILLISECONDS) * rig.shared.rates.relay
	local fired: number = SETTLE + SPRINT + 1
	local seen: number = fired - rewound
	local eye: any = shooter:getState().eye
	local stood: any = chestAt(server, npc, seen)

	-- The bullet's first step is its fire's own tick
	local travel: number = weapon.speed / rig.rate
	local flight: number = math.ceil((stood - eye).Magnitude / travel) - 1

	local command: any = Command.new()
	command.fields = {
		slot = BOW,
		shots = {
			shot(LED, eye, chestAt(server, npc, seen + flight), seen, steps),
			shot(UNLED, eye, stood, seen, steps),
		},
	}

	local wire: any = Command.wire()
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	Command.write(command, wire, Fields.compile(rig.shared.fields), limits)
	client.Move.fire(fired, 0, 0, DELAY, { wire })
	client.flush()
	rig:deliver()
	rig:tick(math.ceil(weapon.range / travel) + 1)

	local results: { [number]: any } = {}
	for _, result: any in Shots.results() do
		results[result.sequence] = result
	end

	local led: any, unled: any = results[LED], results[UNLED]
	if not led or not unled then
		return false, `{#Shots.results()} of the command's 2 shots resolved by the end of the Bow's range`
	elseif not led.strike or led.strike.target ~= npc or led.strike.zone ~= "chest" or led.tick ~= fired + flight then
		local ending: string = led.strike and led.strike.zone or `nothing, for {led.reason}`
		return false, `The shot that led the NPC by {flight} ticks struck {ending} on tick {led.tick}`
	elseif unled.strike or unled.reason ~= "range" then
		local ending: string = unled.strike and unled.strike.zone or `nothing, for {unled.reason}`
		return false, `The shot aimed where the NPC stood at the fire struck {ending} on tick {unled.tick}`
	end

	-- Its aim must have been true, or missing proves nothing: its line meets the chest where that stood at the fire
	local offset: any = stood - unled.origin
	local aside: number = (offset - unled.direction * offset:Dot(unled.direction)).Magnitude
	if aside > rig.shared.hitShapes.Stand.zones.chest.radius then
		return false, `The shot aimed where the NPC stood at the fire passed {aside} studs from its chest there`
	end

	return true, nil
end
