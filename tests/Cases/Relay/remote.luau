--[[
    A serial relay and the front over two stand-in workers, the case in its
    Turn's place, give the same sends, asks, taps, errors, counts and query
    answers, each worker sending back as marks just the asks it should
--]]

--!strict
local Front = require("../../Fixtures/Relay/Front")
local FrontDispatch = require("../../Fixtures/Relay/FrontDispatch")
local RemoteScene = require("../../Fixtures/Relay/RemoteScene")
local RemoteSides = require("../../Fixtures/Relay/RemoteSides")

local WORKERS: number = RemoteSides.workers
local SLOTS: number = RemoteSides.slots
local MASK_BITS: number = 16 -- The sequences before the newest a client's acknowledgment covers
local WRAP: number = 2 ^ 16
local PLAYER: number = RemoteSides.player -- Anti-ESP's kind for a player's body
local PLAYERS: number = 8
local CENTER: vector = vector.create(400, 0, 400)
local SPREAD: number = 50 -- Inside the footsteps' 40-stud walking range for many pairs
local STEP: number = 3 -- Studs a body may move along each axis a run
local JUMP: number = 0.15 -- A body's chance of a jump a run
local HIDDEN_SHARE: number = 0.35 -- A player's chance of having each other player hidden from it at the start
local SHUFFLED_SHARE: number = 0.5 -- And from the shuffle on
local RUNS: number = 30
local EXTRA_WATCHERS: number = 31 -- With the moderator, one more than a target takes
local BUSY: number = 95000 -- B a second of traffic that leaves a viewer little of its 96 KB hard room
local INVALID_SLOT: number = SLOTS -- A slot the slot table never has, whose viewer's turn throws

-- The runs things happen before, as their names say
local LOOK_RUN: number = 3
local HELD_RUN: number = 4
local WATCH_RUN: number = 5
local INVISIBLE_RUN: number = 6
local REVEAL_RUN: number = 7
local SHOT_RUN: number = 8
local VISIBLE_RUN: number = 9
local NEAR_RUN: number = 10
local SHUFFLE_RUN: number = 12
local OVERFULL_RUN: number = 13
local REMOVE_RUN: number = 14
local FAR_RUN: number = 15
local BUSY_RUN: number = 16
local CALM_RUN: number = 20
local RETURN_RUN: number = 18
local DEATH_RUN: number = 21
local THROW_RUN: number = 23
local LEAVE_RUN: number = 26
local REJOIN_RUN: number = 28
local NEAR_DISTANCE: number = 30
local FAR_DISTANCE: number = 1000

type Model = RemoteSides.Model
type Side = RemoteSides.Side
type Client = RemoteSides.Client
type Front = RemoteSides.Front
type Generator = RemoteScene.Generator
type Scene = RemoteScene.Scene

return function (): (boolean, string | nil)
	local model: Model = { kinds = {}, teams = {}, hidden = {}, quiet = {}, traffic = {}, top = 0 }
	local clients: { [any]: Client } = {}
	local front: Front = Front.new(model)

	local serial: Side = RemoteSides.side("serial", model, clients, nil)
	local workers: Side = RemoteSides.side("workers", model, nil, front.overrides)

	local Block: any =
		serial.globals.require(serial.globals.game:GetService("ReplicatedStorage").Packages.Tread.Codec.Block)
	FrontDispatch.attach(front, workers)

	-- The scene's draws, bodies and viewers, and its moves, each made alike on both relays
	local scene: Scene = RemoteScene.new(serial, workers, front, model, clients)
	local random: Generator = scene.random
	local states: { [number]: any } = scene.states
	local commands: { [number]: any } = {}
	local viewers: { any } = scene.viewers
	local players: { any } = scene.players
	local spawn: (kind: string, position: vector) -> number = scene.spawn
	local despawn: (slot: number) -> () = scene.despawn
	local join: (name: string, at: vector, owned: boolean, home: number?) -> any = scene.join
	local leave: (viewer: any) -> () = scene.leave
	local observe: (viewer: any, withheld: boolean) -> () = scene.observe
	local shuffle: (share: number) -> () = scene.shuffle
	local quieten: () -> () = scene.quieten
	local differs: (run: number, tick: number, extras: { any }) -> (string?, number) = scene.differs

	for index: number = 1, PLAYERS do
		local at: vector = CENTER + vector.create((random() - 0.5) * SPREAD, 0, (random() - 0.5) * SPREAD)
		players[index] = join(`Player{index}`, at, true, (index - 1) % WORKERS + 1)
	end

	-- Two teammates, an NPC, a sleeper and a body among them
	model.teams[players[1].slot] = 1
	model.teams[players[2].slot] = 1
	model.teams[players[3].slot] = 2
	spawn("Npc", CENTER + vector.create(10, 0, 0))
	spawn("Sleeper", CENTER + vector.create(-10, 0, 5))
	spawn("Body", CENTER + vector.create(0, 0, -12))

	shuffle(HIDDEN_SHARE)

	-- The target's worker is the other one from its moderator's
	local target: any = players[2]
	local moderator: any = join("Moderator", CENTER + vector.create(0, 0, 900), false, 1)
	observe(target, false)
	observe(moderator, false)
	observe(target, true)

	local extras: { any } = {}
	local thrower: any = nil
	local tick: number = 0
	local failure: string? = nil

	local totals: { [string]: number } = {
		hides = 0,
		reveals = 0,
		looks = 0,
		footsteps = 0,
		records = 0,
		changes = 0,
		withheld = 0,
		frames = 0,
		asks = 0,
		throws = 0,
		overfull = 0,
	}

	for run: number = 1, RUNS do
		--[[
		    The calls between runs, made alike on both relays
		--]]

		local function both(member: string, ...: any)
			serial.Relay[member](...)
			workers.Relay[member](...)
		end

		if run == LOOK_RUN then
			both("setLook", players[3].slot, { head = 7, shirt = 65535 })
		elseif run == WATCH_RUN then
			moderator.target = target.key
			both("revealAll", target.key)
		elseif run == INVISIBLE_RUN then
			both("setInvisible", players[5].slot, true)
		elseif run == REVEAL_RUN then
			both("reveal", players[6].slot)
		elseif run == SHOT_RUN then
			both("shotNear", players[1].key, players[7].slot)
		elseif run == VISIBLE_RUN then
			both("setInvisible", players[5].slot, false)
			both("setLook", players[4].slot, { face = 3 })
		elseif run == NEAR_RUN then
			both("setDistance", players[8].key, NEAR_DISTANCE)
		elseif run == SHUFFLE_RUN then
			shuffle(SHUFFLED_SHARE)
		elseif run == OVERFULL_RUN then
			for index: number = 1, EXTRA_WATCHERS do
				local extra: any = join(`Extra{index}`, CENTER, false, nil)
				extra.target = target.key
				table.insert(extras, extra)
			end
		elseif run == REMOVE_RUN then
			for _, extra: any in extras do
				leave(extra)
			end
		elseif run == FAR_RUN then
			both("setDistance", players[8].key, FAR_DISTANCE)
		elseif run == BUSY_RUN then
			model.traffic[players[3].key] = BUSY
		elseif run == RETURN_RUN then
			moderator.target = nil
			both("revealAll", moderator.key)
		elseif run == CALM_RUN then
			model.traffic[players[3].key] = nil
		elseif run == DEATH_RUN then
			despawn(players[7].slot)
			players[7].slot = nil
		elseif run == THROW_RUN then
			thrower = join("Thrower", CENTER, false, 1)
			thrower.slot = INVALID_SLOT

			-- A viewer after it on its worker, whose turn the throw skips there as it does serially
			join("Follower", CENTER + vector.create(5, 0, 5), false, 1)
		elseif run == THROW_RUN + 1 then
			leave(thrower)
		elseif run == LEAVE_RUN then
			leave(players[8])
		elseif run == REJOIN_RUN then
			-- The same key back with its body, its view and its client's reads started afresh
			local rejoined: any = players[8]
			clients[rejoined.key] = { newest = 0, received = {} }
			rejoined.acknowledged = 0
			rejoined.received = 0
			table.insert(viewers, rejoined)
		end

		if run == HELD_RUN then
			states[players[4].slot].held = { item = 12, skin = 3 }
		end

		-- Every body moves and turns, now and then jumping, and each owned viewer stands where its body does
		for slot: number, state: any in states do
			if model.kinds[slot] == PLAYER then
				state.position += vector.create((random() - 0.5) * 2 * STEP, 0, (random() - 0.5) * 2 * STEP)
				state.facing += (random() - 0.5)
				if random() < JUMP then
					state.jumps = (state.jumps + 1) % 4
					state.lands = (state.lands + 1) % 4
				end
			end
		end

		for _, viewer: any in viewers do
			local slot: number? = viewer.slot
			if slot ~= nil and states[slot] then
				viewer.position = states[slot].position
				viewer.look = vector.create(-math.sin(states[slot].facing), 0, -math.cos(states[slot].facing))
			end
		end

		quieten()
		tick += 1
		serial.log = {}
		workers.log = {}

		local serialRan: boolean, serialError: any = pcall(serial.Relay.run, tick, viewers, states, commands)
		local workersRan: boolean, workersError: any = pcall(workers.Relay.run, tick, viewers, states, commands)
		if serialRan ~= workersRan or (not serialRan and `{serialError}` ~= `{workersError}`) then
			failure = `Run {run} ended "{serialError}" serially and "{workersError}" on the workers`
			break
		elseif not serialRan then
			if string.find(`{serialError}`, "watchers one target takes", 1, true) then
				totals.overfull += 1
			else
				totals.throws += 1
			end
		end

		local why: string?, frames: number = differs(run, tick, extras)
		totals.frames += frames

		if why ~= nil then
			failure = why
			break
		end

		-- What the serial side sent, so the totals show each part of a block was reached
		for _, line: string in serial.log do
			local kind: string = string.match(line, "^(%a+)") :: string
			if kind == "ask" then
				totals.asks += 1
			elseif kind == "withheld" then
				totals.withheld += 1
			end
		end

		-- Each client's acknowledgment of everything it read, which both sides take in the next run
		for _, viewer: any in viewers do
			local client: Client = clients[viewer.key]
			local mask: number = 0
			for back: number = 1, MASK_BITS do
				if client.received[(client.newest - back) % WRAP] then
					mask += 2 ^ (back - 1)
				end
			end

			viewer.acknowledged = client.newest
			viewer.received = mask
		end

		local decoded: any = Block.new()
		for _, line: string in serial.log do
			local bytes: string? = string.match(line, "^block [^ ]* (.*)$")
			if bytes then
				Block.read(buffer.fromstring(bytes), decoded)
				totals.hides += decoded.hideCount
				totals.reveals += decoded.revealCount
				totals.looks += decoded.lookCount
				totals.footsteps += decoded.footstepCount
				totals.records += decoded.recordCount
				totals.changes += decoded.changeCount
			end
		end
	end

	if failure ~= nil then
		return false, failure
	end

	-- Each part the case is for was reached, so the matches above cover it
	for name: string, total: number in totals do
		if total == 0 then
			return false, `No run gave any {name}`
		end
	end

	local unqueued: number? = FrontDispatch.unqueued(front)
	if unqueued ~= nil then
		return false, `No call of kind {unqueued} was queued for a worker`
	end

	for worker: number = 1, WORKERS do
		if front.turned[worker] == 0 then
			return false, `Worker {worker} ran no turn`
		end
	end

	if front.resent == 0 then
		return false, "No view was sent whole into an empty copy after the resend"
	elseif front.marked == 0 or front.quietAsks == 0 then
		return false, `The workers sent back {front.marked} marks, and {front.quietAsks} asks with their quiet bit set`
	end

	return true, nil
end
