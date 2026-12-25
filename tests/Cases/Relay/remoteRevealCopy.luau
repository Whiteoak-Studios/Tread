--[[
    The remote case's front brings a worker view's copy level with a reveal
    at the call, before any next run: a viewer left out of a run while a body
    turned sleeper keys the new kind once revealed, serially and on the front
--]]

--!strict
local Front = require("../../Fixtures/Relay/Front")
local FrontDispatch = require("../../Fixtures/Relay/FrontDispatch")
local RemoteScene = require("../../Fixtures/Relay/RemoteScene")
local RemoteSides = require("../../Fixtures/Relay/RemoteSides")

local LYING: number = RemoteSides.lying -- Anti-ESP's kind for a sleeper's body
local CENTER: vector = vector.create(400, 0, 400)
local BODY_OFFSET: vector = vector.create(5, 0, 0) -- Well inside every viewer's range
local SETTLE_RUNS: number = 2 -- The runs both viewers take before the left-out one, so each is sent the body

type Model = RemoteSides.Model
type Side = RemoteSides.Side
type Client = RemoteSides.Client
type Scene = RemoteScene.Scene

return function (): (boolean, string | nil)
	local model: Model = { kinds = {}, teams = {}, hidden = {}, quiet = {}, traffic = {}, top = 0 }
	local clients: { [any]: Client } = {}
	local front: any = Front.new(model)

	local serial: Side = RemoteSides.side("serial", model, clients, nil)
	local workers: Side = RemoteSides.side("workers", model, nil, front.overrides)
	FrontDispatch.attach(front, workers)

	local scene: Scene = RemoteScene.new(serial, workers, front, model, clients)
	local left: any = scene.join("Left", CENTER, false, 1)
	local stayer: any = scene.join("Stayer", CENTER, false, 2)
	local body: number = scene.spawn("Player", CENTER + BODY_OFFSET)
	local tick: number = 0

	--[[
	    One run of the viewers given on both relays, and why the two differ
	    afterwards, or nil
	--]]

	local function run(viewers: { any }): string?
		tick += 1
		serial.log = {}
		workers.log = {}
		serial.Relay.run(tick, viewers, scene.states, {})
		workers.Relay.run(tick, viewers, scene.states, {})

		return (scene.differs(tick, tick, {}))
	end

	for _ = 1, SETTLE_RUNS do
		local why: string? = run({ left, stayer })
		if why then
			return false, why
		end
	end

	if not serial.Relay.isSent(left.key, body) then
		return false, `{left.key.Name} is not sent slot {body} after {SETTLE_RUNS} runs, so no reveal reaches it`
	end

	-- The body turns sleeper in its slot and life, and a run walks the new kind without the left-out viewer's turn
	for _, side: Side in { serial, workers } do
		side.Slots.setEntry(body, { kind = "Sleeper", rig = "A" })
	end

	model.kinds[body] = LYING

	local why: string? = run({ stayer })
	if why then
		return false, why
	end

	local before: string = buffer.tostring(serial.Relay.keyframe(left.key))
	serial.Relay.reveal(body)
	workers.Relay.reveal(body)

	local serialAfter: string = buffer.tostring(serial.Relay.keyframe(left.key))
	local workersAfter: string = buffer.tostring(workers.Relay.keyframe(left.key))
	if serialAfter == before then
		return false, `The reveal left {left.key.Name}'s serial keyframe as it was, so its kind never changed`
	elseif workersAfter ~= serialAfter then
		return false, `After the reveal, {left.key.Name}'s keyframe on the front kept the copy's old kind`
	end

	return true, nil
end
