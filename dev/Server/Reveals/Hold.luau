--[[
    What each watched viewer holds, rebuilt from the relay tap: seeded from
    its keyframe, changed by each tick's frame, and a watch's own hold
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Ticks = require(script.Parent.Ticks)
local Types = require(ServerScriptService.Server.Config.Types.Reveals)

type Held = Types.Held
type Key = Types.Key
type Viewing = Types.Viewing
type Watch = Types.Watch

local Hold = {}

--[[
    Seeds what a viewer holds from its keyframe, decoded: every character
    it is currently sent, those marked withheld from a spectate's target
    left out
--]]

local function seed(held: Held, keyframe: { [string]: any })
	table.clear(held)

	for _, character: { [string]: any } in keyframe.characters do
		if not character.withheld then
			held[character.record.slot] = character.record.generation
		end
	end
end

Hold.seed = seed

--[[
    What one relay tick's tap frame, decoded, changes in what a viewer
    holds: a reveal starts a slot's life's stretch, and a hide of that life
    ends it, a repeated pending one changing nothing
--]]

local function apply(held: Held, frame: { [string]: any })
	for _, block: { [string]: any } in frame.blocks do
		for _, hide: { [string]: any } in block.hides do
			if held[hide.slot] == hide.generation then
				held[hide.slot] = nil
			end
		end

		for _, reveal: { [string]: any } in block.reveals do
			held[reveal.slot] = reveal.generation
		end
	end
end

Hold.apply = apply

--[[
    A watch of one viewer before its first relay tick: its hold empty until
    its sink's first call seeds it from the keyframe given, and a real
    player's reveal timing over that hold
--]]

function Hold.watcher(
	key: Key,
	name: string,
	real: boolean,
	character: () -> Tread.Character?,
	keyframe: () -> { [string]: any }
): Watch
	local held: Held = {}
	local viewing: Viewing? = nil
	if real then
		viewing = Ticks.viewing(held)
	end

	return {
		key = key,
		name = name,
		real = real,
		character = character,
		keyframe = keyframe,
		seeded = false,
		held = held,
		bodies = {},
		hulls = {},
		viewing = viewing,
		stop = function () end,
	}
end

--[[
    One relay tick's tap frame, decoded, into what a watch's viewer holds:
    its first call seeds the hold from the keyframe taken then, once the
    tick's relay has landed, since a view on a relay worker reads as of the
    run before while a round is out, and a sink connected then is handed
    none of that round's blocks a change record rode in, or none at all
    when no sink observed anything at its dispatch. Every call applies the
    frame
--]]

function Hold.take(watch: Watch, frame: { [string]: any })
	if not watch.seeded then
		watch.seeded = true
		seed(watch.held, watch.keyframe())
	end

	apply(watch.held, frame)
end

return Hold
