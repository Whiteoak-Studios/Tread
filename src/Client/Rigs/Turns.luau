--[[
    One idle turn at a time over the locomotion track. The world rig owns
    the signed remainder, the queue and the root yaw. Its first-person
    copy mirrors the same step and follows the same clock
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Constants)
local Math = require(script.Parent.Parent.Parent.Step.Math)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local TurnSteps = require(script.Parent.Parent.Parent.Config.TurnSteps)

local CAPACITY: number = 4 -- Waiting steps, besides the one playing
local INSTANT: number = 0 -- No fade on cancellation or when dropping a copy
local AUTHORED: number = 1 -- Speed of a track on Play
local YAW_SCALE: number = Constants.YAW_SCALE

type Pair = TurnSteps.Pair

export type Run = {
	left: AnimationTrack,
	right: AnimationTrack,
	active: AnimationTrack?,
	copy: Run?,
	ended: RBXScriptConnection?,
	version: number,
	threshold: number,
	waiting: { boolean }, -- True for left
	overflow: number,
	skipped: number, -- Signed yaw still owed by discarded clips
	planted: number, -- The facing at the last footfall, in yaw steps
	travel: number, -- The granted clip's signed arc, in yaw steps
	phase: number, -- The furthest point this one-shot has reached
	look: number?, -- Owner's unrounded base look in radians
	previous: number?,
	remainder: number,
	epoch: number?,
	platform: number?,
	tick: number?, -- Last actual remote record used, never an extrapolated tick
	position: vector?,
	lands: number?,
}

local Turns = {}

-- A fresh instance from the startup ID, so editing a game's Animation cannot change a later draw
local function track(animator: Animator, id: string): AnimationTrack
	local clip: Animation = Instance.new("Animation")
	clip.AnimationId = id
	local loaded: AnimationTrack = animator:LoadAnimation(clip)
	loaded.Looped = false
	loaded.Priority = Enum.AnimationPriority.Action

	return loaded
end

-- A failed load leaves neither direction available to this rig
function Turns.load(animator: Animator, pair: Pair): Run?
	local ok: boolean, left: any = pcall(track, animator, pair.left)
	if not ok then
		warn(`Tread can't play its left turn: {left}`)
		return nil
	end

	local loaded: boolean, right: any = pcall(track, animator, pair.right)
	if not loaded then
		left:Destroy()
		warn(`Tread can't play its right turn: {right}`)
		return nil
	end

	return {
		left = left,
		right = right,
		version = 0,
		threshold = pair.threshold,
		waiting = {},
		overflow = 0,
		skipped = 0,
		planted = 0,
		travel = 0,
		phase = 0,
		remainder = 0,
	}
end

-- Invalidate a deferred Ended before stopping the track, which can raise that signal itself
local function stop(run: Run)
	run.version += 1

	local ended: RBXScriptConnection? = run.ended
	if ended then
		run.ended = nil
		ended:Disconnect()
	end

	local active: AnimationTrack? = run.active
	if active then
		run.active = nil
		active:Stop(INSTANT)
	end
end

-- A discontinuity abandons the current step and any debt, including a partial step
function Turns.cancel(run: Run?)
	if not run or (run.previous == nil and not run.active and not run.ended) then
		return
	end

	local copy: Run? = run.copy
	if copy then
		run.copy = nil
		stop(copy)
	end

	stop(run)
	table.clear(run.waiting)
	run.skipped = 0
	run.planted = 0
	run.travel = 0
	run.phase = 0
	run.look = nil
	run.previous = nil
	run.remainder = 0
	run.epoch = nil
	run.platform = nil
	run.tick = nil
	run.position = nil
	run.lands = nil
end

--[[
    Adds every signed crossing on the short arc, positive to the left.
    Overflow keeps the newest steps, without ever looping more than the
    bound even for an angle of one yaw step
--]]

function Turns.observe(run: Run, yaw: number, epoch: number, platform: number)
	if not (math.abs(yaw * YAW_SCALE) < math.huge) then
		Turns.cancel(run)
		return
	end

	if run.previous ~= nil and (run.epoch ~= epoch or run.platform ~= platform) then
		Turns.cancel(run)
	end

	local current: number = math.round(yaw * YAW_SCALE) % Constants.ANGLE_STEPS
	local previous: number? = run.previous
	run.previous = current
	run.epoch = epoch
	run.platform = platform

	if previous == nil then
		run.planted = current
		return
	end

	local total: number = run.remainder + Sequence.difference(current, previous)
	local count: number = math.floor(math.abs(total) / run.threshold)
	run.remainder = total - math.sign(total) * count * run.threshold

	local waiting: { boolean } = run.waiting
	local overflow: number = math.max(0, #waiting + count - CAPACITY)
	if overflow > 0 then
		run.overflow += overflow
		local skipped: number = math.sign(total) * math.max(0, count - CAPACITY)
		for _ = 1, math.min(#waiting, overflow) do
			skipped += table.remove(waiting, 1) and 1 or -1
		end

		run.skipped = Sequence.difference(run.skipped + skipped * run.threshold, 0)
	end

	for _ = 1, math.min(count, CAPACITY) do
		table.insert(waiting, total > 0)
	end
end

--[[
    Share dropped yaw across the remaining grants without moving an
    active step. If that would reverse the clip, let an opposite clip
    take it or follow this direction around the wrap
--]]

local function arc(run: Run, left: boolean): number
	local direction: number = left and 1 or -1
	local angle: number = direction * run.threshold
	if run.skipped == 0 then
		return angle
	end

	local count: number = #run.waiting + 1
	if direction * run.skipped <= -run.threshold * count then
		if table.find(run.waiting, not left) then
			return angle
		end

		run.skipped += direction * Constants.ANGLE_STEPS
	end

	local share: number = run.skipped / count
	run.skipped -= share
	return angle + share
end

--[[
    The world track is the clock for both roots. Smoothstep starts and
    ends at rest. Hold through a pause or a reset of TimePosition during
    fade-out until the guarded Ended commits the exact footfall
--]]

function Turns.facing(run: Run): number
	local active: AnimationTrack? = run.active
	if not active then
		return run.planted / YAW_SCALE
	end

	if active.IsPlaying and active.Length > 0 then
		run.phase = math.clamp(active.TimePosition / active.Length, run.phase, 1)
	end

	local t: number = run.phase
	local yaw: number = Math.lerp(run.planted, run.planted + run.travel, t * t * (3 - 2 * t))
	return (yaw % Constants.ANGLE_STEPS) / YAW_SCALE
end

-- A paused pool holds the same step on both copies, whichever rig its speed setter reaches first
function Turns.speed(run: Run?, speed: number)
	local active: AnimationTrack? = run and run.active
	if active then
		active:AdjustSpeed(speed)
	end
end

-- Starts just the leg track, which the game's clip must key only from the hips down
local function play(run: Run, left: boolean, speed: number)
	local active: AnimationTrack = left and run.left or run.right
	run.active = active
	active:Play()
	if speed ~= AUTHORED then
		active:AdjustSpeed(speed)
	end
end

--[[
    A granted switch starts both rigs. The callback lets the next pose ask
    again through the switch cap, never starting another track on its own
--]]

function Turns.start(run: Run, copy: Run?, speed: number)
	if run.active or #run.waiting == 0 or speed == 0 then
		return
	end

	local left: boolean = table.remove(run.waiting, 1) :: boolean
	local active: AnimationTrack = left and run.left or run.right
	run.travel = arc(run, left)
	run.phase = 0
	run.version += 1
	local version: number = run.version
	run.copy = copy
	run.ended = active.Ended:Connect(function ()
		if run.version ~= version or active.IsPlaying then
			return
		end

		run.planted = (run.planted + run.travel) % Constants.ANGLE_STEPS
		run.active = nil
		stop(run)
		run.copy = nil
		if copy then
			stop(copy)
		end
	end)

	play(run, left, speed)
	if copy then
		play(copy, left, speed)
	end
end

-- These tracks belong to this Animator until it ragdolls or leaves the pool for good
function Turns.release(run: Run)
	Turns.cancel(run)
	run.left:Destroy()
	run.right:Destroy()
end

return Turns
