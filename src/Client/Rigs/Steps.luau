--[[
    Supplies an idle rig with the owner's base look or confirmed sample
    yaws in order. One idle step takes a switch grant and the owner's
    copy, when present, starts from the same grant
--]]

--!strict
--!native
local Animate = require(script.Parent.Animate)
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Gates = require(script.Parent.Gates)
local Record = require(script.Parent.Parent.Parent.Codec.Record)
local Sequence = require(script.Parent.Parent.Parent.Codec.Sequence)
local State = require(script.Parent.Parent.Parent.Step.State)
local StateWord = require(script.Parent.Parent.Parent.Codec.StateWord)
local Store = require(script.Parent.Parent.Interpolate.Store)
local TurnSteps = require(script.Parent.Parent.Parent.Config.TurnSteps)
local Turns = require(script.Parent.Turns)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

local RING: number = Store.RING
local TICK_BYTES: number = Store.TICK_BYTES
local RECORD_BYTES: number = Constants.RECORD_BYTES
local YAW_SCALE: number = Constants.YAW_SCALE

type Animated = Animate.Animated
type Entry = Types.Entry
type Limits = Command.Limits
type Pair = TurnSteps.Pair
type Rigs = Types.Rigs
type Run = Turns.Run
type State = State.State

-- One record at a time, without changing a sample or the state that was drawn
local Sample: Record.Record = Record.new()
local Word: StateWord.Word = {
	mode = "Ground",
	posture = "Stand",
	sprint = false,
	aim = false,
	waterLevel = "Dry",
	jumps = 0,
	lands = 0,
	heavy = false,
	epoch = 0,
}

local Steps = {}

-- Drops any pending step, invalidating the completion of the last one even on a retained rig
function Steps.clear(rigs: Rigs, slot: number?)
	local entry: Entry? = slot and rigs._slots[slot]
	local animated: Animated? = entry and entry.animated
	if animated and animated.steps then
		Turns.cancel(animated.steps)
	end
end

-- Only a rig that actually reached idle, with no landing over it, may take a step
local function ready(entry: Entry, pair: Pair): Run?
	local animated: Animated? = entry.animated
	if not animated or not entry.drawn or entry.frozen or entry.dying or entry.body then
		return nil
	elseif animated.wanted or animated.playing ~= animated.tracks.idle or animated.land.IsPlaying then
		return nil
	end

	if not animated.checkedSteps then
		animated.checkedSteps = true
		animated.steps = Turns.load(animated.animator, pair)
	end

	local steps: Run? = animated.steps
	if steps and steps.left.Length > 0 and steps.right.Length > 0 then
		return steps
	end

	return nil
end

-- Only these poses need to wait for the frame's yaw observations before placing the feet
function Steps.idle(rigs: Rigs, entry: Entry, state: State): boolean
	return state.mode == "Ground"
		and state.grounded
		and state.posture == "Stand"
		and state.velocity == vector.zero
		and entry.distance <= rigs._settings.lod.full
end

-- The copy waits for both pairs to load. A pooled rig that once led can be a copy in its next life
local function current(rigs: Rigs, entry: Entry, state: State): Run?
	local pair: Pair? = rigs._steps
	if not pair then
		return nil
	end

	local steps: Run? = Steps.idle(rigs, entry, state) and ready(entry, pair) or nil
	local copy: Entry? = entry.slot == rigs._own and rigs._copy or nil
	if not steps or (copy and not ready(copy, pair)) then
		Steps.clear(rigs, entry.slot)
		return nil
	end

	return steps
end

--[[
    Both owner roots take the world track's phase. The waist makes up
    the difference to the base look, or to the remote's drawn aim.
    The copy stays behind that look even while the feet face away
--]]

function Steps.heading(rigs: Rigs, entry: Entry): (number, number, number)
	local slot: number? = entry.slot or rigs._own
	local world: Entry? = slot and rigs._slots[slot]
	local animated: Animated? = world and world.animated
	local steps: Run? = animated and animated.steps
	if not steps or steps.previous == nil then
		return entry.heading, 0, entry.heading
	end

	local facing: number = Turns.facing(steps)
	local aim: number = steps.look or entry.heading
	local offset: number = Sequence.difference(aim * YAW_SCALE, facing * YAW_SCALE) / YAW_SCALE
	return facing, offset, aim
end

-- A switch is granted only while no locomotion switch needs it. Planting resumes at the first pose after Ended
function Steps.grant(rigs: Rigs, entry: Entry)
	local animated: Animated? = entry.animated
	local steps: Run? = animated and animated.steps
	if not animated or not steps or steps.active or #steps.waiting == 0 or rigs._speed == 0 then
		return
	end

	local copy: Entry? = entry.slot == rigs._own and rigs._copy or nil
	local other: Animated? = copy and copy.animated
	if other then
		other.planted = false
	end
	animated.planted = false
	Turns.start(steps, other and other.steps, rigs._speed)
end

-- A capped switch is asked again each pose. Nothing can advance it from an Animator callback
local function ask(rigs: Rigs, entry: Entry, steps: Run)
	if steps.active or #steps.waiting == 0 or rigs._speed == 0 then
		return
	end

	if rigs._switches.cap then
		Gates.ask(rigs._switches, entry, entry.distance)
	else
		Steps.grant(rigs, entry)
	end
end

-- The frame's own base yaw in radians, before head look, a correction or the cosmetic ease
function Steps.owner(rigs: Rigs, slot: number, state: State, yaw: number)
	local entry: Entry = rigs._slots[slot]
	local steps: Run? = current(rigs, entry, state)
	if steps then
		Turns.observe(steps, yaw, state.epoch, state.platform)
		steps.look = steps.previous and yaw or nil
		ask(rigs, entry, steps)
	end
end

-- One actual record, comparing positions in the platform's space. A skipped move or landing breaks the interval
local function accept(steps: Run, tick: number, records: buffer, index: number, limits: Limits)
	Record.read(records, index * RECORD_BYTES, Sample, limits)
	StateWord.unpack(Sample.word, Word)

	if Word.mode ~= "Ground" or Word.posture ~= "Stand" then
		Turns.cancel(steps)
		return
	end

	if steps.position ~= Sample.position or steps.lands ~= Word.lands then
		Turns.cancel(steps)
	end

	Turns.observe(steps, Sample.yaw, Word.epoch, Sample.platform)
	steps.tick = tick
	steps.position = Sample.position
	steps.lands = Word.lands
end

--[[
    Walks only confirmed records up to the render time, so a frame that
    crossed several records keeps every reversal. The previous record must
    still be in the window. With no such anchor or after a clock jump back,
    seed only the last confirmed yaw. Repeated draws past it add nothing
--]]

function Steps.window(
	rigs: Rigs,
	slot: number,
	state: State,
	ticks: buffer,
	records: buffer,
	base: number,
	head: number,
	count: number,
	at: number,
	limits: Limits
)
	local entry: Entry = rigs._slots[slot]
	local steps: Run? = current(rigs, entry, state)
	if not steps then
		return
	end

	local latest: number? = nil
	local anchor: number? = nil
	local previous: number? = steps.tick

	for back: number = 0, count - 1 do
		local index: number = base + (head - back) % RING
		local tick: number = buffer.readf64(ticks, index * TICK_BYTES)
		if tick > at then
			continue
		end

		latest = latest or back
		if previous == nil or tick < previous then
			break
		elseif tick == previous then
			anchor = back
			break
		end
	end

	if latest == nil then
		Turns.cancel(steps)
		return
	end

	if anchor == nil then
		Turns.cancel(steps)
	end

	local oldest: number = anchor and anchor - 1 or latest
	for back: number = oldest, latest, -1 do
		local index: number = base + (head - back) % RING
		accept(steps, buffer.readf64(ticks, index * TICK_BYTES), records, index, limits)
	end

	ask(rigs, entry, steps)
end

-- The same window as the live pose, without its interpolated or extrapolated facing
function Steps.live(rigs: Rigs, slot: number, state: State)
	Steps.window(
		rigs,
		slot,
		state,
		Store.ringTicks,
		Store.ringRecords,
		slot * RING,
		buffer.readu8(Store.ringHeads, slot),
		buffer.readu8(Store.ringCounts, slot),
		Store.renderTime,
		Store.lookLimits
	)
end

return Steps
