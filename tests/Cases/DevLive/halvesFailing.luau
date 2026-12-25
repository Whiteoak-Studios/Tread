--[[
    LateRevealsHalves fails its run when the booted half fails or throws,
    naming what did, leaves the levers as they started and still prints the
    calibration after the run last
--]]

--!strict
local Halves = require("../../Fixtures/DevLive/Halves")

local HALF: string = Halves.HALF
local BOOTED: string = Halves.BOOTED
local FAILURE: string = Halves.FAILURE
local THROW: string = Halves.THROW
local AFTER: string = Halves.AFTER
local CALIBRATION: string = Halves.CALIBRATION

local runNamer: () -> (string, number?, boolean?, string?) -> string = Halves.runNamer
local mount: (Halves.Answer, (string, number?, boolean?, string?) -> string, boolean) -> Halves.Mounted = Halves.mount
local failing: (failed: string) -> Halves.Answer = Halves.failing
local throwing: (thrown: string) -> Halves.Answer = Halves.throwing
local wrongHalves: (mounted: Halves.Mounted) -> string? = Halves.wrongHalves

type Answer = Halves.Answer
type Mounted = Halves.Mounted

-- One case of the run going wrong: what the run answers and the result it reads
type Variant = {
	kind: string,
	answer: Answer,
	said: string,
}

return function (): (boolean, string | nil)
	local runName: (string, number?, boolean?, string?) -> string = runNamer()

	-- Each way it goes wrong fails the run, naming what did, the levers as they started after, and the calibration
	-- still last
	local variants: { Variant } = {
		{ kind = "booted failing", answer = failing(HALF), said = `Bots {BOOTED}: {FAILURE}` },
		{ kind = "booted throwing", answer = throwing(HALF), said = `Bots {BOOTED}: it threw: {THROW}` },
	}

	for _, variant: Variant in variants do
		local mounted: Mounted = mount(variant.answer, runName, true)
		local ok: boolean, result: string? = mounted.scenario()
		local halvesWrong: string? = wrongHalves(mounted)
		local last: string? = mounted.events[#mounted.events]
		if ok ~= false or result ~= variant.said then
			return false, `With {variant.kind}, the run gave {ok}, {result}`
		elseif #mounted.asked ~= 1 then
			return false, `With {variant.kind}, the run asked for {#mounted.asked} halves, not 1`
		elseif halvesWrong then
			return false, `With {variant.kind}, the run's half read wrong: {halvesWrong}`
		elseif last ~= `{AFTER}{CALIBRATION}` then
			return false, `With {variant.kind}, the run's last line read {last}`
		end
	end

	return true, nil
end
