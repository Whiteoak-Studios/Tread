--[[
    The limiter gives each run the live panel goes through a window of its
    own, indexed from 1, published as JSON under its index as the run ends,
    with its line printed, the line the published JSON gives
--]]

--!strict
local serde = require("@lune/serde")

local Rig = require("../../Fixtures/DevLimiter/Rig")

local QUEUE: string = "Run All + Gates"
local RUN: string = "G3Load"
local EMPTY: string = "Empty" -- A run that ends before any frame is timed
local QUEUE_FRAMES: number = 3 -- Frames each name is running for, each timed from its PreAnimation to its stamp
local RUN_FRAMES: number = 4
local IDLE_FRAMES: number = 2
local BUSY_MS: number = 3.005
local HEARTBEAT_MS: number = 1.005
local DELTA_MS: number = 16.665
local NO_FRAME: string = "no frame held" -- What the line of a window that timed no frame says

type Expected = {
	holds: number, -- Frames it timed, its Stats.HeartbeatTime filed as spun or unspun
	figures: { [string]: any }, -- Its published figures
}

return function (): (boolean, string | nil)
	local rig: Rig.Rig = Rig.new()
	local limiter: any = rig.limiter
	local current: string? = nil

	rig.start(function (): string?
		return current
	end)

	-- Runs a count of frames, each a PreAnimation, BUSY_MS of work, then a Heartbeat and its stamp
	local function frames(count: number)
		for _ = 1, count do
			rig.heartbeatTime(HEARTBEAT_MS)
			rig.preAnimation()
			rig.advance(BUSY_MS)
			rig.heartbeat(DELTA_MS)
		end
	end

	-- A window opens at the Heartbeat that first sees its run, and counts each frame until the Heartbeat that sees
	-- the next, that one's included
	frames(IDLE_FRAMES)
	current = QUEUE
	frames(QUEUE_FRAMES)
	current = RUN
	frames(RUN_FRAMES)
	current = nil
	frames(IDLE_FRAMES)

	current = EMPTY
	rig.heartbeat(DELTA_MS)
	current = nil
	rig.heartbeat(DELTA_MS)

	local expected: { Expected } = {
		{ holds = QUEUE_FRAMES, figures = { name = QUEUE, index = 1, heartbeats = QUEUE_FRAMES } },
		{
			holds = RUN_FRAMES,
			figures = { name = RUN, index = 2, heartbeats = RUN_FRAMES, fpsP10 = 1 / rig.config.frameSeconds },
		},
		{
			holds = 0,
			figures = { name = EMPTY, index = 3, heartbeats = 1, unheld = 1, fpsP10 = 0, busyMs = { max = 0 } },
		},
	}

	local folder: any = rig.storage:FindFirstChild(rig.config.folder)
	local published: number = #folder:GetChildren()
	if published ~= #expected or #rig.printed ~= #expected then
		return false,
			`{#expected} run windows should be published and printed, not {published} published and {#rig.printed} printed`
	end

	for index: number, window: Expected in expected do
		local value: any = folder:FindFirstChild(`{index}`)
		if not value or not value:IsA("StringValue") then
			return false, `Run window {index} should be published as a StringValue named {index}`
		end

		local decoded: { [string]: any } = serde.decode("json", value.Value)
		local wrong: string? = Rig.mismatch(decoded, window.figures, `Run window {index}`)
		if wrong then
			return false, wrong
		end

		local heartbeatTime: { [string]: any } = decoded.heartbeatTimeMs
		local holds: number = heartbeatTime.spun.count + heartbeatTime.unspun.count
		if holds ~= window.holds then
			return false, `Run window {index} should count {window.holds} holds, not {holds}`
		end

		local line: string = rig.printed[index]
		if line ~= limiter.line(decoded) then
			return false, `Run window {index} printed "{line}", not its JSON's line`
		end

		local saysNone: boolean = string.find(line, NO_FRAME) ~= nil
		if saysNone ~= (holds == 0) then
			return false, `Run window {index}'s line should say "{NO_FRAME}" only when it held no frame: "{line}"`
		end
	end

	return true, nil
end
