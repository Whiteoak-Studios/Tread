--[[
    Validate a server's entire outstanding worker round before Landing
    takes even its first view. Simulation stops during a round. A changed
    pose here is an external edit, not movement from the next fixed step.
--]]

--!strict
--!native
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Config.Types.Relay)

type State = State.State
type Viewer = Types.Viewer
type Recipient = {
	key: Types.Key,
	slot: number?,
	position: vector,
	target: Types.Key?,
	look: vector?,
}

type Pose = {
	slot: number,
	position: vector,
	velocity: vector,
	facing: number,
	mode: State.Mode,
	moveMode: State.MoveMode,
	posture: State.Posture,
	lean: number,
	eyeHeight: number,
	epoch: number,
	platform: number,
}

local Revision: (() -> number)? = nil
local Policy: number = 0
local Dispatched: number = 0
local Captured: number = 0
local Bodies: { [number]: State } = {}
local Poses: { Pose } = {}
local Count: number = 0
local Audience: { Recipient } = {}

local Authorization = { rejected = function () end }

-- The server supplies the stamp covering edits, life changes and withdrawn teams.
function Authorization.start(revision: () -> number, rejected: () -> ())
	Authorization.rejected = rejected
	Revision = revision
end

-- A visibility or spectate change can be undone again before the same finish.
function Authorization.invalidate()
	Policy += 1
end

-- Keep only what can change the audience or its sight lines. Reuse the arrays at their high water marks.
function Authorization.capture(states: { [number]: State }, viewers: { Viewer })
	local read = Revision
	if not read then
		return
	end

	Dispatched = read()
	Captured = Policy
	Bodies = states
	Count = 0

	for slot: number, state: State in states do
		Count += 1
		local pose: Pose = Poses[Count] or {} :: Pose
		pose.slot = slot
		pose.position = state.position
		pose.velocity = state.velocity
		pose.facing = state.facing
		pose.mode = state.mode
		pose.moveMode = state.moveMode
		pose.posture = state.posture
		pose.lean = state.lean
		pose.eyeHeight = state.eyeHeight
		pose.epoch = state.epoch
		pose.platform = state.platform
		Poses[Count] = pose
	end

	for index: number, viewer: Viewer in viewers do
		local copy: Recipient = Audience[index] or {} :: Recipient
		copy.key = viewer.key
		copy.slot = viewer.slot
		copy.target = viewer.target
		copy.position = viewer.position
		copy.look = viewer.look
		Audience[index] = copy
	end

	for index: number = #Audience, #viewers + 1, -1 do
		Audience[index] = nil
	end
end

-- Compare against the actual authoritative tables, not the worker hand-in or its shadow.
function Authorization.current(viewers: { Viewer }): boolean
	local read = Revision
	if not read then
		return true
	elseif read() ~= Dispatched or Policy ~= Captured or #Audience ~= #viewers then
		return false
	end

	for index: number = 1, Count do
		local pose: Pose = Poses[index]
		local state: State? = Bodies[pose.slot]
		if
			not state
			or state.position ~= pose.position
			or state.velocity ~= pose.velocity
			or state.facing ~= pose.facing
			or state.mode ~= pose.mode
			or state.moveMode ~= pose.moveMode
			or state.posture ~= pose.posture
			or state.lean ~= pose.lean
			or state.eyeHeight ~= pose.eyeHeight
			or state.epoch ~= pose.epoch
			or state.platform ~= pose.platform
		then
			return false
		end
	end

	for index: number, viewer: Viewer in viewers do
		local copy: Recipient = Audience[index]
		if
			viewer.key ~= copy.key
			or viewer.slot ~= copy.slot
			or viewer.target ~= copy.target
			or viewer.position ~= copy.position
			or viewer.look ~= copy.look
		then
			return false
		end
	end

	return true
end

return Authorization
