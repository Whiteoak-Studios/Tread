--[[
    Before start neither a hold nor the answers run, and once started a
    second hold, a slice inside a hold and a release with no hold out are
    each refused
--]]

--!strict
local Environment = require("../../Environment")
local HeldScene = require("../../Fixtures/AntiEsp/HeldScene")
local Twins = require("../../Fixtures/AntiEsp/Twins")

local HARNESS: string = "tests/Fixtures/AntiEsp/Harness.luau"
local LYING_SHARE: number = 1 -- Seconds, the harness's whole slice, so each slice tests its sleepers first in one order

type Side = Twins.Side

return function (): (boolean, string | nil)
	-- Before start, neither a hold nor the answers run
	local Unstarted: any = Environment.load(HARNESS)
	if pcall(Unstarted.AntiEsp.hold) or pcall(Unstarted.AntiEsp.answers, {}) then
		return false, "A hold or the answers ran before AntiEsp.start"
	end

	-- The held case's side, its round's answers taken at its start as that case takes them before its hold
	local held: Side = HeldScene.new(LYING_SHARE).held
	local now: number = 0 -- The schedule's clock, which a slice inside the hold would run on
	held.AntiEsp.answers(held.viewers)

	held.AntiEsp.hold()

	if pcall(held.AntiEsp.hold) then
		return false, "A second hold was taken while one was out"
	elseif pcall(held.AntiEsp.run, 1, now) then
		return false, "A slice ran inside a hold"
	end

	held.AntiEsp.release()

	if pcall(held.AntiEsp.release) then
		return false, "A release ran with no hold out"
	end

	return true, nil
end
