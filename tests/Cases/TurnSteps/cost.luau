--[[
    The dev cost wrapper must pass the sleeper flag through to the
    same track picker. A wrapped draw and its later wake both keep
    the usual locomotion switch count
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")
local TurnRig = require("../../Trials/TurnRig")

local SLOT: number = 7
local COST: string = "dev/Client/Cost"

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local folder: any = roblox.Instance.new("Folder")
	local config: any = roblox.Instance.new("ModuleScript")
	config.Name = "Config"
	config.Parent = folder
	local cost: any = roblox.Instance.new("ModuleScript")
	cost.Name = "Cost"
	cost.Parent = folder
	local files: { [any]: string } = {}
	Kit.sync(cost, COST, files)
	local results: { [any]: any } = { [config] = { cost = { split = true } } }
	local load: (any) -> any = Kit.loader(loaded.game, files, results, loaded.require)
	local Wrappers: any = load(cost.Wrappers)
	local test: any = TurnRig.new(nil)
	local window: any = { switching = 0 }
	test.Animate.pose = Wrappers.play(window, test.Animate.pose)
	local state: any = test.checkout(SLOT)
	state.posture = "Downed"
	test.frame(SLOT, state, 0, nil, true)
	local animated: any = test.rigs._slots[SLOT].animated
	assert(animated.tracks.downed.Looped, "The cost wrapper dropped the sleeping flag")
	test.frame(SLOT, state, 0, nil, true)
	assert(window.switching == 1, "A repeated sleeping draw overcounted track switches")
	state.posture = "Stand"
	test.frame(SLOT, state, 0)
	assert(not animated.tracks.downed.Looped and window.switching == 2, "The cost wrapper lost the wake")
	test.rigs:destroy()
	return true, nil
end
