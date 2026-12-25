--[[
    A moderator's clip on this screen: its playback started over the live
    characters, which go back to the pool while it runs, and their return
    once it ends
--]]

--!strict
local Clips = {}

local Block = require(script.Parent.Parent.Codec.Block)
local Callbacks = require(script.Parent.Callbacks)
local ClientTypes = require(script.Parent.Config.Types.Client)
local Interpolate = require(script.Parent.Interpolate)
local Playback = require(script.Parent.Playback)
local PlaybackTypes = require(script.Parent.Config.Types.Playback)
local State = require(script.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Types)

type Platform = State.Platform
type Playback = PlaybackTypes.Playback
type Self = ClientTypes.Client
type Slot = Types.Slot

local fire: <A...>(listeners: { [{ nil }]: (A...) -> () }, A...) -> () = Callbacks.fire

--- Plays a moderator's clip as the taps recorded it: its keyframe first,
--- then the target's observed frames from the keyframe's tick on, and
--- optionally the withheld frames over the same ticks. It never yields.
--- Every live rig goes back to the pool while it runs, a frozen body's for
--- good, its rigs come from the client's own pool with slots that name no
--- player, and getEye gives its eye and look, while prediction and the
--- live characters carry on unseen. It errors, changing nothing, while
--- another playback runs, and on a clip this client can't read.
--- @method play
--- @within Client
--- @param ticks { buffer } -- The keyframe, then the observed frames, oldest first
--- @param withheld { buffer }? -- The withheld frames over the same ticks, oldest first
--- @return Playback -- What renders it and ends it

function Clips.play(self: Self, ticks: { buffer }, withheld: { buffer }?): Playback
	if self._playback then
		error("client:play plays one clip at a time, and one is playing", 2)
	end

	local platforms: { Platform } = {}
	for _, platform: Platform in self._platforms do
		table.insert(platforms, platform)
	end

	local playback: Playback = Playback.new({
		rigs = self._rigs,
		world = self._world,
		collision = self._collision,
		platforms = platforms,
		clock = self._ticks,
		layout = self._layout,
		limits = self._limits,
		rates = self._rates,
		eye = self._eye,
		look = self._look,

		spawned = function (slot: Slot, rig: Model)
			fire(self._spawned, slot, rig)
		end,

		despawned = function (slot: Slot)
			fire(self._despawned, slot)
		end,

		heard = function (step: Block.Footstep)
			self:_hear(step)
		end,

		ended = function ()
			self:_resume()
		end,
	}, ticks, withheld)

	-- Every live rig goes back to the pool, which holds one a slot, so no live rig is drawn beside the clip's
	for slot: number in table.clone(self._rigged) do
		self:_despawn(slot)
	end

	-- A frozen body is no open stretch's, so it goes too, and the playback's end draws none again
	for slot: number in self._kept do
		self:_despawn(slot)
	end

	self._playback = playback

	return playback
end

--[[
    Ends the playback on the live characters: every live stretch still
    open is drawn again, each told to the spawn, while the owner's and the
    spectated target's rigs come back on the next frame as they first did
--]]

function Clips._resume(self: Self)
	self._playback = nil

	-- Whiteoak TODO: a body a live death laid down before play has no stretch of its own, so it stays undrawn until
	-- its own reveal; keep each such body's last drawn state through the playback and lay it down again here, once a
	-- moderator's review shows the gap
	Interpolate.revealOpen()
end

return Clips
