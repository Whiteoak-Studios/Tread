--[[
    A shot fired while leaning all the way into a wall starts on the shooter's
    side of it, the game's clearance off its face, where the lean with no wall
    there would have carried it nearer
--]]

--!strict
local DevServer = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

local DELAY: number = 150 -- Milliseconds of interpolation delay each Move reports, inside the rewind's clamp
local REWOUND: number = 5 -- Relay ticks the shot's render time lies behind its command: the round trip and the delay
local SETTLE: number = 30 -- Ticks for the shooter to land and its eye to settle
local LEANED: number = 10 -- Commands the lean is held for, the last one carrying the shot
local UNARMED: number = 0 -- The slot of a command with no shot
local AKM: number = 1 -- The fixture weapon's hotbar slot
local FLIGHT: number = 10 -- Ticks the shot has to resolve in, past the 5 its range takes

--[[
    Fires one command's Move from the shooter's client, carried across
    before the next tick
--]]

local function send(rig: Rig.Rig, client: any, command: any)
	local Fields: any = rig:require(rig.tread.Codec.Fields)
	local Move: any = rig:require(rig.tread.Codec.Move)

	local move: any = Move.new()
	local commands: { any } = { command }
	local acknowledged: number, received: number = 0, 0 -- No relay block has reached the shooter
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local layout: any = Fields.compile(rig.shared.fields)
	Move.encode(move, commands, #commands, acknowledged, received, DELAY, layout, limits)
	client.Move.fire(move.command, move.acknowledged, move.received, move.delay, move.commands)
	client.flush()
	rig:deliver()
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Shots: any = dev.require(dev.game:GetService("ServerScriptService").Server.Fixtures.Shots)

	local rig: Rig.Rig = Rig.new(function (_: any, settings: any)
		settings.beforeCommand = Shots.queue
	end)

	local server: any = rig:start()
	Shots.start(server, rig.shared, rig.settings)

	local fixtures: any = rig.globals.game:GetService("ServerScriptService").Fixtures.Step
	local Command: any = rig:require(rig.tread.Codec.Command)
	local Course: any = rig:require(fixtures.Course)
	local Math: any = rig:require(rig.tread.Step.Math)
	local wall: any = rig:require(fixtures.Geometry).wall
	local step: any = rig.shared.step

	local client: any = rig:require(rig.tread.Network.Client)
	client.flush()
	rig:deliver()

	-- The shooter faces along the wall, its hull a skin off the face, so a lean to its right goes into the wall
	local face: number = wall.center.x - wall.size.x / 2
	local feetX: number = face - step.radius - rig:require(rig.tread.Constants).SKIN
	local shooter: any = server:create(rig.mock.players[1], rig:at(feetX, wall.center.z))
	rig:tick(SETTLE)

	local last: number = SETTLE + LEANED
	for number: number = SETTLE + 1, last do
		local command: any = Command.new()
		command.number = number
		command.lean = step.lean
		command.fields = { slot = UNARMED, shots = {} }

		if number == last then
			-- Fired level along the wall
			local seen: number = number - REWOUND
			local shot: any = { sequence = 1, class = 0, renderTick = seen, fraction = 0, yaw = 0, pitch = 0 }
			command.fields = { slot = AKM, shots = { shot } }
		end

		send(rig, client, command)
		rig:tick(1)
	end

	local results: { any } = Shots.results()
	for _ = 1, FLIGHT do
		if #results > 0 then
			break
		end

		rig:tick(1)
	end

	if #results ~= 1 then
		return false, `{#results} shots resolved within {FLIGHT} ticks of the one fired`
	end

	-- A full lean tilts the eye about the waist, which has to reach past the clearance for the case to prove anything
	local held: number = face - step.clearance
	local tilt: number = math.rad(step.lean)
	local waist: number = rig.shared.hitShapes.Stand.waist
	local up: number = Math.quantizeEye(step.eyeStanding) - waist
	local unblocked: number = feetX + up * math.sin(tilt)
	if unblocked <= held then
		return false, `The lean puts the eye at x {unblocked} with no wall, short of {held}, so the case proves nothing`
	end

	-- The wall holds the lean's way across and leaves its drop, so the height shows the shooter leaned all the way
	local origin: any = results[1].origin
	local leaned: number = shooter:getState().root.Y + waist + up * math.cos(tilt)
	local failure: string? = Course.near("the shot's start along x", origin.X, held)
		or Course.near("the shot's start along y", origin.Y, leaned)
	if failure then
		return false, failure
	end

	return true, nil
end
