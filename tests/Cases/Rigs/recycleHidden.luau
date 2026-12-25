--[[
    With recycling on, a culled player leaves the scene and its rig is
    available for a different slot. A failing undress hook still leaves
    nothing visible. Only the rig's Animator drives its pose.
--]]

--!strict
local Environment = require("../../Environment")

local FIRST: number = 4
local NEXT: number = 5
local RIGS: string = "src/Client/Rigs/init.luau"
local TEMPLATE: string = "tests/Fixtures/Rigs/Rig.luau"

return function (): (boolean, string | nil)
	local Rigs: any = Environment.load(RIGS)
	local Rig: any = Environment.load(TEMPLATE)
	local calls: { any } = {}
	local settings: any = Rig.settings(calls)
	settings.pool = { spare = 1, recycleHidden = true }
	local rigs: any = Rigs.new(settings, Rig.drawDistance, Rig.collision())
	local rig: any = rigs:checkout(FIRST, {})
	local host: any = rig:FindFirstChildOfClass("Humanoid")
	if not host or host.EvaluateStateMachine or host.AutoRotate or host.AutomaticScalingEnabled then
		return false, "The rig lacks its inert animation host"
	elseif not host:FindFirstChildOfClass("Animator") or rig:FindFirstChildOfClass("AnimationController") then
		return false, "The recycling rig needs its only Animator under the Humanoid"
	elseif not settings.rig:FindFirstChildOfClass("AnimationController") then
		return false, "The pool changed the original template"
	end

	-- Mount as the first draw would, without loading animation assets in Lune
	rig.Parent = rigs._folder
	rigs._slots[FIRST].drawn = true
	rigs:hold(FIRST, { item = 2 })
	if rigs:freeze(FIRST) or #rigs._frozen ~= 0 then
		return false, "A recycling pool accepted a visible frozen silhouette"
	end

	local first: any = rigs._slots[FIRST]
	first.placed = vector.zero
	first.lifts = true
	first.queued = true
	table.insert(rigs._queued, first)
	rigs:release(FIRST)
	if first.placed or first.lifts or first.queued or #rigs._queued > 0 then
		return false, "The old placement or a pending move survived a release"
	elseif rig.Parent or #rigs._pool ~= 1 or rigs._slots[FIRST] then
		return false, "The hidden rig is still in the scene or its slot"
	elseif calls[3].hook ~= "hold" or calls[3].held or calls[4].hook ~= "undress" then
		return false, "A released rig kept an item or its outfit"
	end

	local reused: any = rigs:checkout(NEXT, {})
	if reused ~= rig or reused.Parent or rigs._slots[NEXT].holding or rigs._slots[NEXT].frozen then
		return false, "The next slot did not receive a clean, hidden rig"
	end

	reused.Parent = rigs._folder
	rigs._slots[NEXT].drawn = true
	settings.undress = function ()
		error("Fixture undress failed")
	end

	local released: boolean = pcall(rigs.release, rigs, NEXT)
	if released or rigs._slots[NEXT] or #rigs._pool > 0 or #rigs._rigs > 0 then
		return false, "A failing undress hook left a model in the pool"
	end

	rigs:destroy()
	return true, nil
end
