--[[
    The memory case's changes: the deck each step draws one from, each made
    the same on both sides of a scene but for memory's own switch, which
    comes on again a few steps after a change turns it off
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local MemoryScene = require("./MemoryScene")

local STRAY: number = 9 -- Studs a walk moves a body across each axis, centered on 0
local SPEED: number = 20 -- A walking body's velocity, studs a second for each stud of its step
local LOW: vector = vector.create(-60, 0, -80) -- The field's corners every body and added wall stays inside
local HIGH: vector = vector.create(60, 0, 40)
local POSTURES: { string } = { "Stand", "Crouch", "Downed" }
local SIZES: { vector } =
	{ vector.create(16, 6, 1), vector.create(8, 4, 1), vector.create(10, 8, 2), vector.create(1, 8, 20) }
local TURNS: { number } = { -0.6, -0.3, 0, 0.3, 0.6 } -- An added wall's turn about the vertical, in radians
local WALL_HEIGHT: number = 2 -- An added or moved wall's center above the ground
local PUSH: vector = vector.create(0, 0, 1) -- Added to a pushed body's velocity, so a zero step still pushes it
local STRIDE: vector = vector.create(60, 0, 0) -- The strider's drift, past which its leading ray clears its wall
local OFF_STEPS: number = 4 -- The most steps memory stays off once the scene turns it off
local ON: boolean = true -- Verdict memory's switch
local OFF: boolean = false

-- What the roll picks from, still bodies and their postures oftener than walks, and "none" for no change
local DECK: { string } = {
	"walk",
	"walk",
	"stop",
	"stop",
	"stop",
	"viewerWalk",
	"viewerStop",
	"viewerStop",
	"posture",
	"posture",
	"posture",
	"swim",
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
	"push",
	"lookAhead",
	"stride",
	"stride",
	"crouch",
	"crouch",
	"dive",
	"dive",
	"none",
	"none",
	"none",
}

local wallPart: (folder: any, at: vector, size: vector, turn: number) -> any = MemoryScene.wallPart

type Scene = MemoryScene.Scene
type Side = MemoryScene.Side

-- The changes a scene's steps make
export type Events = {
	change: () -> string, -- One step's change, memory's switch first, named as the deck names it
}

local MemoryEvents = {}

--[[
    The changes made to a scene, each counted in reached by its name when
    the seed draws it and it changes something
--]]

function MemoryEvents.new(scene: Scene, reached: { [string]: number }): Events
	local roll: (count: number) -> number = scene.roll
	local plain: Side = scene.plain
	local remembering: Side = scene.remembering
	local both: (change: (built: Side) -> ()) -> () = scene.both
	local targets: { string } = scene.targets
	local walkers: { string } = scene.walkers
	local seeing: { string } = scene.seeing
	local connected: { [string]: boolean } = scene.connected

	--[[
	    A place moved inside the field's corners
	--]]

	local function inField(at: vector): vector
		return vector.create(math.clamp(at.x, LOW.x, HIGH.x), at.y, math.clamp(at.z, LOW.z, HIGH.z))
	end

	--[[
	    A walk's step across the ground, drawn on each axis
	--]]

	local function stray(): vector
		return vector.create(roll(STRAY) - STRAY // 2, 0, roll(STRAY) - STRAY // 2)
	end

	--[[
	    A spot anywhere in the field, at a height
	--]]

	local function spot(height: number): vector
		local span: vector = HIGH - LOW

		return vector.create(LOW.x + roll(span.x), height, LOW.z + roll(span.z))
	end

	--[[
	    A body walked a step, with the velocity that step gives, its
	    viewer's place with it
	--]]

	local function walk(name: string)
		local step: vector = stray()
		local slot: number = plain.slots[name]
		local at: vector = inField(plain.harness.states[slot].position + step)

		both(function (built: Side)
			local viewer: any = nil
			for _, each: any in built.viewers do
				if each.slot == slot then
					viewer = each
				end
			end

			built.harness:move(slot, at, viewer)
			built.harness.states[slot].velocity = step * SPEED
		end)
	end

	--[[
	    One field of a body's state set the same on both sides
	--]]

	local function setState(name: string, field: string, value: any)
		local slot: number = plain.slots[name]
		both(function (built: Side)
			built.harness.states[slot][field] = value
		end)
	end

	-- The steps left before memory, turned off by the scene, comes on again
	local offFor: number = 0

	--[[
	    One change to the world, the same on both sides but for memory's own
	    switch
	--]]

	local function happen(event: string)
		local target: string = targets[roll(#targets) + 1]
		local viewer: string = seeing[roll(#seeing) + 1]

		if event == "walk" then
			walk(target)
		elseif event == "stop" then
			setState(target, "velocity", vector.zero)
		elseif event == "viewerWalk" then
			walk(viewer)
		elseif event == "viewerStop" then
			setState(viewer, "velocity", vector.zero)
		elseif event == "posture" then
			setState(target, "posture", POSTURES[roll(#POSTURES) + 1])
		elseif event == "swim" then
			local slot: number = plain.slots[target]
			local swimming: boolean = plain.harness.states[slot].mode == "Swim"
			setState(target, "mode", swimming and "Ground" or "Swim")
		elseif event == "teleport" then
			local name: string = walkers[roll(#walkers) + 1]
			local slot: number = plain.slots[name]
			local at: vector = spot(0)

			both(function (built: Side)
				local moved: any = nil
				for _, each: any in built.viewers do
					if each.slot == slot then
						moved = each
					end
				end

				built.harness:move(slot, at, moved)
				built.harness.states[slot].velocity = vector.zero
				built.AntiEsp.moved(slot)
			end)
		elseif event == "wallAdded" then
			local at: vector = spot(WALL_HEIGHT)
			local size: vector = SIZES[roll(#SIZES) + 1]
			local turn: number = TURNS[roll(#TURNS) + 1]

			both(function (built: Side)
				local part: any = wallPart(built.folder, at, size, turn)
				table.insert(built.walls, part)
				built.folder.DescendantAdded:Fire(part)
			end)
		elseif event == "wallRemoved" and #plain.walls > 0 then
			local index: number = roll(#plain.walls) + 1

			both(function (built: Side)
				local part: any = table.remove(built.walls, index)
				built.folder.DescendantRemoving:Fire(part)
				part.Parent = nil
			end)
		elseif event == "wallMoved" and #plain.walls > 0 then
			local index: number = roll(#plain.walls) + 1
			local at: vector = spot(WALL_HEIGHT)
			local turn: number = TURNS[roll(#TURNS) + 1]

			both(function (built: Side)
				local part: any = built.walls[index]
				part.CFrame = roblox.CFrame.new(at.x, at.y, at.z) * roblox.CFrame.Angles(0, turn, 0)
				built.AntiEsp.occludersChanged()
			end)
		elseif event == "intoWall" and #plain.walls > 0 then
			local index: number = roll(#plain.walls) + 1
			local slot: number = plain.slots[viewer]
			local center: any = plain.walls[index].CFrame.Position
			local at: vector = vector.create(center.X, 0, center.Z)

			both(function (built: Side)
				for _, each: any in built.viewers do
					if each.slot == slot then
						built.harness:move(slot, at, each)
					end
				end

				built.AntiEsp.moved(slot)
			end)
		elseif event == "memory" then
			-- Off for a few steps, the strider's drift changing while it is, so turning it on must drop what it kept
			if not remembering.AntiEsp.memoryOn() then
				return
			end

			remembering.AntiEsp.useMemory(OFF)
			offFor = roll(OFF_STEPS) + 1
			happen("stride")
		elseif event == "life" then
			-- The harness's new life takes every other free slot of the kind in turn, which a sleeper can't past the reserve
			local slot: number = plain.slots[target]
			local _, entry: any = plain.harness.Slots.get(slot)
			if entry.kind == "Sleeper" then
				return
			end

			both(function (built: Side)
				built.harness:reborn(slot)
			end)
		elseif event == "sleep" then
			local slot: number = plain.slots.Crawler
			local _, entry: any = plain.harness.Slots.get(slot)
			local kind: string = entry.kind == "Sleeper" and "Player" or "Sleeper"

			both(function (built: Side)
				built.harness.Slots.setEntry(slot, { kind = kind, rig = "A" })
			end)
		elseif event == "leave" then
			local index: number = roll(#plain.viewers) + 1
			both(function (built: Side)
				built.AntiEsp.leave(built.viewers[index].key)
			end)
		elseif event == "push" then
			setState(target, "velocity", stray() * SPEED + PUSH)
		elseif event == "stride" then
			local striding: boolean = plain.harness.states[plain.slots.Strider].velocity ~= vector.zero
			setState("Strider", "velocity", striding and vector.zero or STRIDE)
		elseif event == "crouch" then
			setState("Croucher", "posture", POSTURES[roll(#POSTURES) + 1])
		elseif event == "dive" then
			local swimming: boolean = plain.harness.states[plain.slots.Croucher].mode == "Swim"
			setState("Croucher", "mode", swimming and "Ground" or "Swim")
		elseif event == "lookAhead" then
			local index: number = roll(#plain.viewers) + 1
			local name: string = plain.viewers[index].key.Name
			local on: boolean = connected[name]
			connected[name] = not on

			both(function (built: Side)
				local key: any = built.viewers[index].key
				if on then
					built.harness.Connections.remove(key)
				else
					built.harness.Connections.add(key)
				end
			end)
		else
			return
		end

		reached[event] += 1
	end

	--[[
	    One step's change: memory on again once its steps off are done, then
	    a draw from the deck, made, and given by its name
	--]]

	local function change(): string
		if offFor > 0 then
			offFor -= 1
			if offFor == 0 then
				remembering.AntiEsp.useMemory(ON)
			end
		end

		local name: string = DECK[roll(#DECK) + 1]
		happen(name)

		return name
	end

	return {
		change = change,
	}
end

return MemoryEvents
