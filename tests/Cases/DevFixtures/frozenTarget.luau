--[[
    A lag-switcher sprints, holds its Moves and then lets them go, and a
    shooter at a 0.1 s round trip fires at where it stood frozen: the shot
    strikes it, and the same shot led as if it had kept sprinting misses
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local Environment = require("../../Environment")
local Rig = require("../../Fixtures/Server/Rig")

local Volt = require("@volt")

local CLIENT: string = "src/Network/Client.luau"
local VOLT: string = "ReplicatedStorage.Packages.Volt"
local TURN: number = 2 * math.pi
local DELAY: number = 150 -- Milliseconds of interpolation delay each Move reports, inside the rewind's clamp
local REWOUND: number = 5 -- Relay ticks a command's expected render time lies behind it: the 0.1 s round trip and the delay
local SETTLE: number = 30 -- Ticks for both bodies to land and the shooter's eye to settle
local SPRINT: number = 10 -- Ticks the switcher sprints on its own Moves before the switch
local HELD: number = 10 -- Ticks the switch holds its Moves, half a second
local UNARMED: number = 0 -- The switcher's empty hands
local AKM: number = 1 -- The fixture weapon's hotbar slot
local RANGE_TICKS: number = 5 -- The AKM's 750 studs at 150.15 a tick
local CLOSE: number = 1e-6

-- A shot claiming a render tick, aimed from a point at another with its look packed as the dev table packs it
local function shot(sequence: number, from: any, to: any, renderTick: number, steps: number): { [string]: number }
	local direction: any = (to - from).Unit

	return {
		sequence = sequence,
		class = 0,
		renderTick = renderTick,
		fraction = 0,
		yaw = math.round(math.atan2(-direction.X, -direction.Z) / TURN * steps) % steps,
		pitch = math.round(math.asin(direction.Y) / TURN * steps),
	}
end

-- A command for a tick with these game fields, its move and buttons at rest
local function command(rig: Rig.Rig, number: number, fields: { [string]: any }): any
	local made: any = rig:require(rig.tread.Codec.Command).new()
	made.number = number
	made.fields = fields

	return made
end

-- The switcher's command for a tick: a sprint straight ahead, which its yaw of 0 points along -Z
local function sprint(rig: Rig.Rig, number: number): any
	local made: any = command(rig, number, { slot = UNARMED, shots = {} })
	made.forward = 1
	made.sprint = true

	return made
end

-- Fires one Move of one command from a client, carried across before the next tick
local function send(rig: Rig.Rig, network: any, made: any)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local Move: any = rig:require(rig.tread.Codec.Move)

	local move: any = Move.new()
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	Move.encode(move, { made }, 1, 0, 0, DELAY, Fields.compile(rig.shared.fields), limits)
	network.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
	network.flush()
	rig:deliver()
end

-- How far a point lies from a line through an origin along a unit direction
local function offLine(point: any, origin: any, direction: any): number
	local relative: any = point - origin

	return (relative - direction * relative:Dot(direction)).Magnitude
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Shots: any = dev.require(dev.game:GetService("ServerScriptService").Server.Fixtures.Shots)

	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.beforeCommand = Shots.queue
	end)

	local server: any = rig:start()
	Shots.start(server, rig.shared, rig.settings)

	-- Commands' clock stands still, so each Move's command queues for no time and its rewind is REWOUND exactly
	rig:require(rig.tread.Server.Commands).setClock(function (): number
		return 0
	end)

	local constants: any = rig:require(rig.tread.Constants)
	local stand: any = rig.shared.hitShapes.Stand
	local center: any = (stand.zones.chest.from + stand.zones.chest.to) / 2
	local standIn: number = rig.shared.ticks.standIn

	-- The shooter's client joins the mock as its player, and the switcher is a bot on a client of its own
	local client: any = rig:require(rig.tread.Network.Client)
	client.flush()
	rig:deliver()

	local bot: any = rig.mock:addBot("Switcher")
	local transport: any = rig.mock:connectBot(bot)
	local switcher: any = Environment.load(CLIENT, {
		[VOLT] = {
			start = function (schema: any): any
				return Volt.start(schema, transport)
			end,
		},
	})

	switcher.flush()
	rig:deliver()

	-- The switcher sprints along -Z across the shooter's line of fire, which runs along -X
	local shooter: any = server:create(rig.mock.players[1], rig:at(5, 4))
	local target: any = server:create(bot, rig:at(-20, 15))
	rig:tick(SETTLE)

	local roots: { [number]: any } = {} -- The switcher's feet after each tick, where the server stood it

	-- Runs one tick and keeps where the switcher stands after it
	local function run(tick: number)
		rig:tick(1)
		roots[tick] = target:getState().root
	end

	local last: number = SETTLE + SPRINT -- The tick of its last real command before the switch
	for tick: number = SETTLE + 1, last do
		send(rig, switcher, sprint(rig, tick))
		run(tick)
	end

	-- The switch holds every Move, so the server steps the switcher on stand-ins
	local released: number = last + HELD + 1
	for tick: number = last + 1, released - 1 do
		run(tick)
	end

	-- The switch lets go: each held Move arrives after its tick has run, and the switcher sprints on
	for tick: number = last + 1, released - 1 do
		send(rig, switcher, sprint(rig, tick))
	end

	local fired: number = released + REWOUND - 1 -- The shot's tick, whose render time is the switcher's last tick held
	local frozen: number = fired - REWOUND
	for tick: number = released, fired - 1 do
		send(rig, switcher, sprint(rig, tick))
		run(tick)
	end

	-- One shot where the switcher stood at the shot's render time, and one led as if it had kept its last stride
	local stride: any = roots[last] - roots[last - 1]
	local eye: any = shooter:getState().eye
	local aim: any = roots[frozen] + center
	local led: any = roots[last] + stride * (frozen - last) + center
	local steps: number = constants.ANGLE_STEPS
	local shots: { any } = { shot(1, eye, aim, frozen, steps), shot(2, eye, led, frozen, steps) }

	send(rig, switcher, sprint(rig, fired))
	send(rig, client, command(rig, fired, { slot = AKM, shots = shots }))
	run(fired)
	rig:tick(RANGE_TICKS - 1)

	local late: number = #rig:reportedFor("late", bot)
	local results: { any } = Shots.results()
	if late ~= HELD then
		return false, `The {HELD} held Moves gave {late} late reports, so the release never reached the server late`
	elseif #results ~= 2 then
		return false, `{#results} of the two shots resolved`
	end

	local hit: any = results[1].sequence == 1 and results[1] or results[2]
	local miss: any = results[1].sequence == 2 and results[1] or results[2]

	local struck: any = hit.strike
	if not struck or struck.target ~= target or struck.zone ~= "chest" then
		local what: string = struck and `{struck.zone} of {struck.target.player.Name}` or `nothing, {hit.reason}`
		return false, `The shot at the frozen switcher's chest struck {what}`
	elseif hit.fired ~= fired or math.abs(hit.renderTime - frozen) > CLOSE or not hit.inside then
		local rewound: string = `rewound to {hit.renderTime}, inside the band {hit.inside}`
		return false, `The shot fired on {hit.fired} was {rewound}, not fired on {fired} and rewound to {frozen}`
	elseif miss.strike or miss.reason ~= "range" then
		local what: string = miss.strike and `struck its {miss.strike.zone}` or `ended for {miss.reason}`
		return false, `The shot led as if the switcher had kept sprinting {what}`
	end

	-- Held, the server repeats its last command's sprint for ticks.standIn ticks and then stands it still
	local drift: number = (roots[frozen] - (roots[last] + stride * standIn)).Magnitude
	if drift > constants.POSITION_QUANTUM then
		return false, `With its Moves held the switcher stood {drift} studs off {standIn} strides past its last command`
	end

	-- The case has power only if the switcher's chest at the present stood clear of the shot's line
	local apart: number = offLine(roots[fired] + center, hit.origin, hit.direction)
	if apart <= stand.body.radius then
		return false,
			`The switcher stood {apart} studs off the line at the present, inside its body, so it proves nothing`
	end

	return true, nil
end
