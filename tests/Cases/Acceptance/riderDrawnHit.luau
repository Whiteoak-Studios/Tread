--[[
    The dev fixture's shot strikes a rider on a rising lift where the
    shooter's screen draws it, on the lift as it stands now, and neither
    beside it nor where the lift stood at the render time
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Rig = require("../../Fixtures/Server/Rig")

local LIFT: number = 9
local LIFT_X: number = -20 -- Where the lift stands, clear of every fixture part
local LIFT_Z: number = -15
local LIFT_HEIGHT: number = 5 -- Studs over the floor it rests at
local SHOOTER_Z: number = 25 -- The shooter's place across the floor, looking at the lift
local DROP: number = 0.5 -- Studs over the lift the rider is built at
local SETTLE: number = 40 -- Ticks run, both bodies landed and the rider drawn long before the last
local RISING: number = 6 -- The last of them the lift rises on
local RISE: number = 2 -- Studs it rises on each, so a tick's lag misses the chest
local RANGE: number = 100 -- Studs a shot is tested along

--[[
    The shooter's screen in the rig's environment: Tread's interpolation
    fed by every slot entry and relay block its client hears, drawing over
    the world given

    @ screen | the client's own world, its platforms registered on it
--]]

local function watch(rig: Rig.Rig, screen: any): any
	local tread: any = rig.tread
	local client: any = rig:require(tread.Network.Client)
	local fields: any = rig:require(tread.Codec.Fields)
	local interpolate: any = rig:require(tread.Client.Interpolate)
	local example: any = rig:require(rig.globals.game:GetService("ServerScriptService").Fixtures.Config.Example)

	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local layout: any = fields.compile(rig.shared.fields)
	interpolate.start(example.client().interpolation, rig.shared.rates, limits, layout, screen)

	client.Slots.on(interpolate.slots)
	client.Relay.on(function (data: buffer)
		interpolate.receive(data)
	end)
	client.flush()
	rig:deliver()

	return interpolate
end

return function (): (boolean, string | nil)
	local dev: DevServer.Loaded = DevServer.load()
	local Shots: any = dev.require(dev.game:GetService("ServerScriptService").Server.Fixtures.Shots)

	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	Shots.start(server, rig.shared, rig.settings)

	local Engine: any = rig:require(rig.tread.Step.Engine)
	local Platforms: any = rig:require(rig.tread.Step.Platforms)
	local Riders: any = rig:require(rig.globals.game:GetService("ServerScriptService").Fixtures.Step.RiderParity)

	-- The same lift on the server and on the shooter's screen
	local bottom: any = roblox.Vector3.new(LIFT_X, rig.floor + LIFT_HEIGHT, LIFT_Z)
	local screen: any = Riders.world()
	server:addPlatform(Riders.lift(LIFT, bottom, SETTLE - RISING, RISE))
	Platforms.add(screen, Riders.lift(LIFT, bottom, SETTLE - RISING, RISE))

	local interpolate: any = watch(rig, screen)
	local shooter: any = server:create(rig.mock.players[1], rig:at(LIFT_X, SHOOTER_Z))
	local target: any = server:create(rig.mock:addBot("Rider"), roblox.CFrame.new(LIFT_X, bottom.Y + DROP, LIFT_Z))

	for _ = 1, SETTLE do
		rig:tick(1)
		rig:deliver()
		interpolate.frame(1 / rig.rate)
	end

	local pose: any = rig:require(rig.tread.Step.State).new()
	local drawn: boolean = interpolate.pose(target._slot, pose)
	if not drawn or pose.platform ~= LIFT then
		return false,
			`After {SETTLE} ticks the target was drawn {drawn}, on platform {pose.platform}, not riding {LIFT}`
	end

	local stand: any = rig.shared.hitShapes.Stand
	local middle: any = (stand.zones.chest.from + stand.zones.chest.to) / 2
	local eye: any = shooter:getState().eye
	local renderTime: number = interpolate.renderTime()

	-- The drawn rider's chest with the lift where it stands on a tick
	local function chestOn(tick: number): any
		return Engine.toVector3(pose.position + Platforms.at(screen, LIFT, tick)) + middle
	end

	-- What a shot from the shooter's eye strikes first, aimed at a point with the present its screen drew
	local function fire(at: any): any
		local direction: any = (at - eye).Unit
		local strike: any = Shots.test(shooter, eye, eye + direction * RANGE, renderTime, SETTLE)

		return strike
	end

	local chest: any = chestOn(SETTLE)
	local struck: any = fire(chest)
	if not struck or struck.target ~= target or struck.zone ~= "chest" then
		return false, `Aimed at the chest as drawn, at {chest}, the shot struck {struck and struck.zone or "nothing"}`
	end

	local aside: any = fire(chest + roblox.Vector3.new(2 * stand.body.radius, 0, 0))
	if aside then
		return false, `Aimed a body's width beside the drawn chest, the shot struck {aside.zone}`
	end

	-- The render time counts relay ticks, and the lift's path simulation ticks
	local rates: any = rig.shared.rates
	local behind: any = chestOn(renderTime * rates.simulation / rates.relay)
	local late: any = fire(behind)
	if late and late.zone == "chest" then
		return false,
			`Aimed where the lift stood at the render time, {chest.Y - behind.Y} studs lower, it struck the chest`
	end

	return true, nil
end
