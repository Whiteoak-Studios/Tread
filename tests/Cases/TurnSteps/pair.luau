--[[
    A bad optional pair disables only turn steps. Ordinary client
    refusals and the shared hash are untouched. A valid game angle
    changes the crossing count.
--]]

--!strict
local Environment = require("../../Environment")
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7

return function (): (boolean, string | nil)
	local Example: any = Environment.load("tests/Fixtures/Config/Example.luau")
	local Config: any = Environment.load("src/Config.luau")
	local Steps: any = Environment.load("src/Config/TurnSteps.luau")
	local shared: any = Example.shared()
	local hash: number = Config.hash(shared)
	local client: any = Example.client()
	local pair: any = TurnRig.pair()
	local blank: any = TurnRig.pair()
	blank.left.AnimationId = " "
	local invalid: { any } = {
		false,
		{},
		SLOT,
		"left",
		{ right = pair.right },
		{ left = pair.left },
		{ left = pair.left, right = pair.left },
		{ left = pair.left, right = SLOT },
		{ left = pair.left, right = pair.right, extra = true },
		blank,
		TurnRig.pair(-1),
		TurnRig.pair(0),
		TurnRig.pair(0.0001),
		TurnRig.pair(181),
		TurnRig.pair(math.huge),
		TurnRig.pair(0 / 0),
	}

	for _, value: any in invalid do
		assert(Steps.read(value) == nil, "A malformed pair enabled turn steps")
	end

	client.turnSteps = table.freeze({ left = pair.left })
	assert(Config.client(shared, table.freeze(client)) == nil, "A partial pair survived boot")
	assert(client.turnSteps.right == nil, "Validation wrote into the caller's settings")
	local bad: any = Example.client()
	bad.turnSteps = "wrong"
	bad.animations.idle = nil
	local valid: boolean, reason: any = pcall(Config.client, shared, bad)
	assert(
		not valid and string.find(tostring(reason), "client.animations.idle", 1, true),
		"Turn validation hid another config error"
	)
	local good: any = Example.client()
	good.turnSteps = TurnRig.pair(90)
	local snapshot: any = Config.client(shared, good)
	good.turnSteps.left.AnimationId = "rbxassetid://194"
	good.turnSteps.angle = 30
	assert(
		snapshot.left == TurnRig.left and snapshot.threshold == 16384 and Config.hash(shared) == hash,
		"A client option changed shared parity or lost its angle"
	)

	local absent: any = TurnRig.new(nil)
	absent.settings.turnSteps = pair
	local state: any = absent.checkout(SLOT)
	state.facing = math.rad(30)
	absent.frame(SLOT, state, 30)
	TurnRig.check(absent.rigs._slots[SLOT], 30, 30)
	state.facing = math.rad(120)
	absent.frame(SLOT, state, 120)
	TurnRig.check(absent.rigs._slots[SLOT], 120, 120)
	assert(
		absent.rigs._steps == nil and absent.rigs._slots[SLOT].animated.steps == nil,
		"A boot without settings loaded turn tracks"
	)
	absent.rigs:destroy()
	return true, nil
end
