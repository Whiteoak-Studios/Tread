--[[
    A footfall reaches the current spawn once, even when two keys share
    a marker name and one model plays the clip for several lives.
--]]

--!strict
local roblox: any = require("@lune/roblox")

local Environment = require("../../Environment")
local Handle = require("../../Fixtures/Client/Handle")
local TurnRig = require("../../Trials/TurnRig")

local ANIMATE: string = "src/Client/Rigs/Animate/init.luau"
local FIRST: number = 7
local SECOND: number = 8
local LIFE: number = 1
local START: number = 50
local SETTLE: number = 6 -- Frames that carry the render clock past the reveal or hide
local FAR: number = 700 -- Beyond the fixture's aim and full detail, inside draw distance
local STEP: string = "Footstep"

type Reached = (value: string) -> ()
type Mark = { slot: any, name: string, value: string }

-- The track can deliver a queued marker even after it stops.
local function signals(track: any)
	local listeners: { [string]: Reached } = {}
	track.listeners = listeners

	function track.GetMarkerReachedSignal(_: any, name: string): any
		return {
			Connect = function (_: any, callback: Reached): any
				assert(not listeners[name], "One track subscribed twice to a marker")
				listeners[name] = callback
				return {
					Disconnect = function (_: any)
						listeners[name] = nil
					end,
				}
			end,
		}
	end
end

return function (): (boolean, string | nil)
	-- Stand in for the engine's clip read and track signals. The fixture uses one ID for every state.
	local reads: number = 0
	local clip: any = roblox.Instance.new("Folder")
	for _, className: string in { "KeyframeMarker", "KeyframeMarker", "MarkerCurve", "StringValue" } do
		local item: any = roblox.Instance.new(className)
		item.Name = if className == "KeyframeMarker" then STEP else className
		item.Parent = clip
	end

	local provider: any = {}
	function provider.GetAnimationClipAsync(_: any, _: string): any
		reads += 1
		return clip
	end

	local services: any = {}
	function services.GetService(_: any, name: string): any
		assert(name == "AnimationClipProvider", name)
		return provider
	end

	local test: any = TurnRig.new(nil)
	local rigs: any = test.rigs
	local load: any = test.Animate.load
	test.Animate.markers = Environment.load(ANIMATE, nil, { globals = { game = services } }).markers
	test.Animate.load = function (...: any): any
		local animated: any = load(...)
		for _, track: any in animated.tracks do
			signals(track)
		end
		return animated
	end

	local rig: any = Handle.new({ start = false })
	rig.pool.module.new = function (): any
		return rigs
	end

	local client: any = rig.start()
	local spawns: { any } = {}
	local heard: { Mark } = {}
	local stopSpawns: () -> () = client:onSpawned(function (slot: any, _: any)
		table.insert(spawns, slot)
	end)
	local stopMarkers: () -> () = client:onMarker(function (slot: any, name: string, value: string)
		table.insert(heard, { slot = slot, name = name, value = value })
	end)

	rig.handshake()
	rig.slots({ { slot = FIRST, generation = LIFE, rig = "A" }, { slot = SECOND, generation = LIFE, rig = "A" } })
	local tick: number = START

	local function draw(slot: number, distance: number, queued: Reached?)
		local word: number = rig.word({})
		local prior: any = { position = vector.create(0, 0, distance - 1), word = word }
		rig.relay({
			tick = tick,
			reveals = {
				{ slot = slot, generation = LIFE, kind = "Player", past = { { age = 1, record = prior } } },
			},
			records = {
				{ slot = slot, generation = LIFE, position = vector.create(0, 0, distance), word = word },
			},
		})
		if queued then
			local before: number = #heard
			queued("Previous")
			assert(#heard == before, "A queued marker fired for a new slot before its first draw")
		end
		rig.frames(SETTLE)
		tick += SETTLE
	end

	draw(FIRST, 0)
	local animated: any = rigs._slots[FIRST].animated
	local track: any = animated.playing
	assert(track == animated.tracks.walk, "The two moving samples started no walk")
	local listeners: { [string]: Reached } = track.listeners
	assert(reads == 1 and listeners[STEP] and listeners.MarkerCurve, "The clip's two marker names were not read once")
	assert(not listeners.StringValue, "A non-marker was connected")
	listeners[STEP]("Left")
	assert(#heard == 1 and heard[1].slot == spawns[1], "The first footfall missed its spawn")
	assert(heard[1].name == STEP and heard[1].value == "Left", "The marker name or parameter changed")

	-- The player hides, then returns beyond full detail with the same rig and a new spawn.
	rig.relay({ tick = tick, hides = { { slot = FIRST, generation = LIFE, culled = true } } })
	rig.frames(SETTLE)
	tick += SETTLE
	assert(track.speed == 0, "The hidden rig's track kept advancing")
	listeners[STEP]("Hidden")
	assert(#heard == 1, "A marker escaped while the slot was hidden")

	draw(FIRST, FAR)
	assert(animated.animator.PreferLodEnabled and track.speed > 0, "The distant track did not resume at lower detail")
	listeners[STEP]("Right")
	assert(#heard == 2 and heard[2].slot == spawns[2] and heard[2].value == "Right", "The reveal lost a footfall")

	-- Free the slot and reuse the same track for another player.
	rig.slots({ { slot = FIRST, generation = LIFE } })
	assert(not track.IsPlaying, "A pooled track kept playing")
	listeners[STEP]("Released")
	assert(#heard == 2, "A marker escaped while the rig was pooled")
	draw(SECOND, 0, listeners[STEP])
	assert(rigs._slots[SECOND].animated.playing == track and reads == 1, "The reused rig reloaded the clip")
	listeners[STEP]("Left")
	assert(#heard == 3 and heard[3].slot == spawns[3] and heard[3].slot.id == SECOND, "The old slot took a footfall")

	rigs:pose(SECOND, test.State.new(), rigs._drawDistance + 1, 0)
	listeners[STEP]("Outside")
	assert(#heard == 3, "A marker escaped from beyond the draw distance")

	stopMarkers()
	stopSpawns()
	rigs:destroy()
	assert(next(listeners) == nil, "A track retained marker listeners after destruction")
	clip:Destroy()
	return true, nil
end
