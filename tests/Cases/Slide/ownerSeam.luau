--[[
    A slide crosses a ramp seam where the sweep reaches one side and
    rounding puts the feet on the other. Replay from each owner packet
    must apply the same slope on the following tick
--]]

--!strict
local Environment = require("../../Environment")
local Game = require("../../Fixtures/Codec/Game")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local EMPTY_BYTES: number = 44 -- The 42 fixed bytes and two empty block lengths
local UPHILL_X: number = -1.984375 -- Two ticks from the seam at 60 Hz
local DOWNHILL_X: number = -0.490234375 -- One tick from the seam at 20 Hz
local DOWNHILL_Y: number = 500.1796875 -- Resting height on the 10 degree ramp
local SPEED: number = 18

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local tread: any = globals.game:GetService("ReplicatedStorage").Packages.Tread
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Slides: any = globals.require(fixtures.Step.Slides)
	local Owner: any = globals.require(tread.Codec.OwnerState)
	local State: any = globals.require(tread.Step.State)
	local Fields: any = globals.require(tread.Codec.Fields)
	local layout: any = Fields.compile({ command = {}, rules = {}, server = {}, slot = {}, held = {} })
	local sent: buffer = buffer.create(EMPTY_BYTES)
	local replayed: buffer = buffer.create(EMPTY_BYTES)

	for _, uphill: boolean in { true, false } do
		local rate: number = uphill and 60 or 20
		local tilt: number = uphill and 25 or 10
		local ramp: any = Slides.ramp("Ramp", 0, tilt, 0)
		local parts: { any } = { Slides.parts[1], ramp }
		local settings: any = Slides.settings({ maxSlope = 35 })
		local world: any = Slides.world(settings, nil, rate, parts)
		local replica: any = Slides.world(settings, nil, rate, parts)
		replica.isServer = false
		local feet: vector = uphill and vector.create(UPHILL_X, Slides.resting, 0)
			or vector.create(DOWNHILL_X, DOWNHILL_Y, 0)
		local server: any = Slides.state(feet, true)
		local owner: any = State.new()
		local order: any = Slides.command()
		order.forward, order.crouch, order.yaw = 1, true, uphill and Slides.east or Slides.west
		server.mode, server.posture = "Slide", "Crouch"
		server.velocity = vector.create(uphill and SPEED or -SPEED, 0, 0)
		if not uphill then
			server.groundNormal = vector.create(-math.sin(math.rad(tilt)), math.cos(math.rad(tilt)), 0)
		end

		for tick: number = 1, 3 do
			local bytes: number = Owner.write(server, sent, 0, layout, Game.limits)
			Owner.read(sent, 0, bytes, owner, layout, Game.limits)
			local repeated: any = table.clone(order)
			repeated.pressed = table.clone(order.pressed)
			Slides.advance(server, world, order, 1)
			Slides.advance(owner, replica, repeated, 1)
			Owner.write(server, sent, 0, layout, Game.limits)
			Owner.write(owner, replayed, 0, layout, Game.limits)
			if server.mode ~= "Slide" or buffer.tostring(sent) ~= buffer.tostring(replayed) then
				return false,
					`{tilt} degree seam at tick {tick} gave {server.mode} {server.velocity} vs {owner.mode} {owner.velocity}`
			end
		end
	end

	return true, nil
end
