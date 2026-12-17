--[[
    The limiter's stamps give the latest start it accepted and the latest
    stamp's finish, so a frame's start and the last frame's finish before
    its stamp runs; a refused start moves neither, and reading reads no clock
--]]

--!strict
local Rig = require("../../Fixtures/DevLimiter/Rig")

local DELTA_MS: number = 16.665 -- Each frame's Heartbeat

type Frame = {
	busyMs: number, -- Its work before its Heartbeat
	spillMs: number?, -- What its stamp runs after a PreAnimation that comes before it
}

local FRAMES: { Frame } = {
	{ busyMs = 2.005 },
	{ busyMs = 20.005, spillMs = 1.005 },
}

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local limiter: any = rig.limiter

	rig.start(function (): string?
		return nil
	end)

	local finished: number = 0 -- The last frame's finish, 0 before the first

	-- The stamps read against the start and finish expected, or the reason they read otherwise
	local function stamped(start: number, finish: number, when: string): string?
		local clock: number = rig.now()
		local began: number, ended: number = limiter.stamps()

		if rig.now() ~= clock then
			return "Reading the stamps should read no clock"
		elseif began ~= start or ended ~= finish then
			return `{when}, the stamps read {began} and {ended}, not {start} and {finish}`
		end

		return nil
	end

	for index: number, frame: Frame in FRAMES do
		local start: number = rig.now()
		rig.preAnimation()
		rig.advance(frame.busyMs)

		local wrong: string? = stamped(start, finished, `At frame {index}'s PreSimulation`)
		if wrong then
			return false, wrong
		end

		rig.preAnimation()

		wrong = stamped(start, finished, `After frame {index}'s second PreAnimation`)
		if wrong then
			return false, wrong
		end

		rig.heartbeat(DELTA_MS, true)

		if frame.spillMs then
			rig.preAnimation()
			rig.advance(frame.spillMs)
		end

		local finish: number = rig.now()
		rig.flush()

		wrong = stamped(start, finish, `After frame {index}'s stamp ran`)
		if wrong then
			return false, wrong
		end

		finished = finish
	end

	return true, nil
end
