--[[
    A clip whose relay ticks pass the u16 wrap is read with each frame's
    tick unwrapped from the one before, so a walker past the wrap is drawn
    at its record there
--]]

--!strict
local Clip = require("../../Fixtures/Playback/Clip")
local Handle = require("../../Fixtures/Client/Handle")

local WIRE: number = 2 ^ 16
local K: number = WIRE - 3 -- The keyframe's relay tick, three before the wrap
local FRAMES: number = 8 -- Frames at K to K + 7, the last five past the wrap
local WALKER: number = 5
local TARGET: number = 9
local GENERATION: number = 1
local PAST: number = 6 -- Ticks after the keyframe the walker is drawn at, past the wrap
local CLOSE: number = 1e-6

-- Where the walker's record on a tick after the keyframe puts it
local function placeAt(index: number): vector
	return vector.create(index, 0, 0)
end

return function (): (boolean, string | nil)
	local rig: any = Handle.new()
	local handle: any = rig.handle
	rig.handshake()

	local clip: any = Clip.new(rig)
	local log: any = Clip.log(rig)
	local relay: number = rig.shared.rates.relay

	local walker: { [string]: any } = { slot = WALKER, generation = GENERATION, kind = "Player", record = {} }
	local ticks: { buffer } = { clip.keyframe({ tick = K, characters = { walker } }) }

	for index: number = 0, FRAMES - 1 do
		local tick: number = (K + index) % WIRE
		local record: { [string]: any } = { slot = WALKER, generation = GENERATION, position = placeAt(index) }

		table.insert(
			ticks,
			clip.frame({
				tick = tick,
				blocks = { { tick = tick, records = { record } } },
				owner = { slot = TARGET, generation = GENERATION, state = clip.state(vector.zero, tick), lag = 0 },
			})
		)
	end

	local played: boolean, playback: any = pcall(handle.play, handle, ticks)
	if not played then
		return false, `client:play refused a clip across the wrap: {playback}`
	end

	local count: number = #log.poses
	playback:render(PAST / relay)

	local drawn: any = log.since(count)[WALKER]
	local expected: vector = placeAt(PAST)
	if drawn == nil then
		return false, "The walker wasn't drawn past the wrap"
	elseif vector.magnitude(drawn.position - expected) > CLOSE then
		return false, `The walker was drawn at {drawn.position} past the wrap, not its record's {expected}`
	end

	playback:destroy()

	return true, nil
end
