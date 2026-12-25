--[[
    Through a seeded scene of moving, crouching, swimming and teleporting
    bodies, walls added, removed and moved, and memory flipped, every slice
    gives memory off's verdicts, counts and fail-opens, on fewer engine rays
--]]

--!strict
local MemoryEvents = require("../../Fixtures/AntiEsp/MemoryEvents")
local MemoryScene = require("../../Fixtures/AntiEsp/MemoryScene")

local STEPS: number = 400
local SLICE: number = 60 -- Seconds a full slice may take, so neither side's tests run out on a loaded machine
local LYING_SHARE: number = SLICE -- The whole slice, so each slice tests its sleepers first in one order
local DELAYS: { number } = { 1 / 60, 1 / 30, 0.1, 0.2 } -- Seconds from one slice to the next, the last past the fail-open
local SLICINGS: number = 6 -- A step runs no slice for 0 of these, a starved one for 1 and a full one for the rest

-- Every change a step may make, each of which the seed must reach
local EVENT_NAMES: { string } = {
	"walk",
	"stop",
	"viewerWalk",
	"viewerStop",
	"posture",
	"swim",
	"teleport",
	"wallAdded",
	"wallRemoved",
	"wallMoved",
	"intoWall",
	"memory",
	"life",
	"sleep",
	"leave",
	"push",
	"lookAhead",
	"stride",
	"crouch",
	"dive",
}

type Events = MemoryEvents.Events
type Scene = MemoryScene.Scene
type Side = MemoryScene.Side

return function (): (boolean, string | nil)
	local scene: Scene = MemoryScene.new(LYING_SHARE)
	local roll: (count: number) -> number = scene.roll
	local plain: Side = scene.plain
	local remembering: Side = scene.remembering
	local both: (change: (built: Side) -> ()) -> () = scene.both
	local asked: { number } = scene.asked

	local reached: { [string]: number } = {}
	for _, name: string in EVENT_NAMES do
		reached[name] = 0
	end

	local events: Events = MemoryEvents.new(scene, reached)

	--[[
	    Every reason, count and answer the same on both sides, or what
	    differed
	--]]

	local function differs(): string?
		for index: number, viewer: any in plain.viewers do
			for _, target: number in asked do
				local reason: string = plain.AntiEsp.reason(viewer.key, target)
				local other: string = remembering.AntiEsp.reason(remembering.viewers[index].key, target)
				if reason ~= other then
					return `{viewer.key.Name}'s pair with slot {target} was {reason} against memory's {other}`
				end
			end
		end

		local tests: number, hidden: number, failOpens: number = plain.AntiEsp.counts()
		local keptTests: number, keptHidden: number, keptFailOpens: number = remembering.AntiEsp.counts()
		local lying: number, waiting: number = plain.AntiEsp.lying()
		local keptLying: number, keptWaiting: number = remembering.AntiEsp.lying()

		if tests ~= keptTests or hidden ~= keptHidden or failOpens ~= keptFailOpens then
			return `the counts were {tests}, {hidden}, {failOpens} against memory's {keptTests}, {keptHidden}, {keptFailOpens}`
		elseif lying ~= keptLying or waiting ~= keptWaiting then
			return `the lying counts were {lying} and {waiting} against memory's {keptLying} and {keptWaiting}`
		end

		local answers: any = plain.AntiEsp.answers(plain.viewers)
		local keptAnswers: any = remembering.AntiEsp.answers(remembering.viewers)
		if buffer.tostring(answers.visible) ~= buffer.tostring(keptAnswers.visible) then
			return "the answers' visible rows differed"
		end

		return nil
	end

	local now: number = 0
	local plainRays: number = 0
	local keptRays: number = 0
	local keptTotal: number = 0
	local boxTotal: number = 0
	local hiddenSeen: number = 0
	local clearSeen: number = 0

	for step: number = 1, STEPS do
		local name: string = events.change()

		-- A new tick, so every body's eye is found again
		both(function (built: Side)
			built.harness.world.clock += 1
		end)

		for index: number, viewer: any in plain.viewers do
			local other: any = remembering.viewers[index]
			for _, target: number in asked do
				if target ~= viewer.slot then
					plain.AntiEsp.isHidden(viewer, target)
					remembering.AntiEsp.isHidden(other, target)
				end
			end
		end

		local slicing: number = roll(SLICINGS)
		if slicing ~= 0 then
			now += DELAYS[roll(#DELAYS) + 1]
			local budget: number = SLICE
			if slicing == 1 then
				budget = 0
			end

			both(function (built: Side)
				built.harness:slice(now, budget)
			end)

			local kept: number, boxRays: number = remembering.harness:remembered()
			local cast: number = #plain.harness.rays
			local remembered: number = #remembering.harness.rays

			if remembered + boxRays > cast then
				return false,
					`Step {step}'s slice cast {remembered} rays and {boxRays} box rays, past the other's {cast}`
			end

			plainRays += cast
			keptRays += remembered
			keptTotal += kept
			boxTotal += boxRays
		end

		local differed: string? = differs()
		if differed then
			return false, `After step {step} ({name}), {differed}`
		end

		for _, viewer: any in plain.viewers do
			for _, target: number in asked do
				local reason: string = plain.AntiEsp.reason(viewer.key, target)
				if reason == "Hidden" then
					hiddenSeen += 1
				elseif reason == "Clear" then
					clearSeen += 1
				end
			end
		end
	end

	for _, name: string in EVENT_NAMES do
		if reached[name] == 0 then
			return false, `The seed never reached a {name}`
		end
	end

	if not (keptRays < plainRays) or keptTotal == 0 or boxTotal == 0 then
		return false,
			`Memory cast {keptRays} rays against {plainRays}, with {keptTotal} kept tests and {boxTotal} box rays`
	elseif hiddenSeen == 0 or clearSeen == 0 then
		return false, `The scene left {hiddenSeen} hidden and {clearSeen} clear pairs, so its walls decided nothing`
	end

	return true, nil
end
