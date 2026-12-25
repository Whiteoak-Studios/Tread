--[[
    The remote case's model of the relay's front over two stand-in workers:
    the stub the workers' side loads as its Turn, over a Turn of a VM of its
    own, and its replay of each turn from the workers' results
--]]

--!strict
local Environment = require("../../Environment")
local FrontDispatch = require("./FrontDispatch")
local RemoteSides = require("./RemoteSides")
local StandIn = require("./StandIn")

local TURN: string = "src/Server/Relay/Turn.luau"
local TURN_PATH: string = "ReplicatedStorage.Packages.Tread.Server.Relay.Turn"
local WORKERS: number = RemoteSides.workers
local SLOTS: number = RemoteSides.slots

type Model = RemoteSides.Model
type Front = RemoteSides.Front

local dispatch: (front: Front, viewers: { any }) -> () = FrontDispatch.dispatch
local made: (front: Front, key: any) -> () = FrontDispatch.made
local queue: (front: Front, worker: number, kind: number, key: any, slot: number, value: number) -> () =
	FrontDispatch.queue
local marks: (model: Model, viewer: any, slot: number) -> boolean = RemoteSides.marks

local Front = {}

--[[
    The front's replay of one turn at Turn.turn, in the serial order the
    front's turn loop calls it: the viewer's asks and marks merged back in
    walk order through its isHidden, each checked against the rule for a
    mark, then its sends, taps and heard sequences through its ports, and
    last the error a throwing turn gave its worker
--]]

local function replay(front: Front, viewer: any, back: number?)
	local Wire: any = front.Wire
	local ports: any = front.ports
	local index: number = front.index[viewer]
	local key: any = viewer.key

	if back ~= front.expected[index] then
		error(`The front's back for {key.Name} was {back}, where its dispatch handed {front.expected[index]}`)
	elseif front.watching[key] ~= nil then
		front.watching[key] = nil
	end

	local reader: any = front.readers[front.homes[key]]
	if not Wire.nextTurn(reader) or reader.place ~= front.placeOf[index] then
		error(`The front's turn for {key.Name} found its worker's results out of step`)
	end

	local keys: { any } = {}
	for at: number = 1, reader.recipientCount do
		keys[at] = front.keys[reader.recipients[at]]
	end

	local watchers: { any } = { table.unpack(keys, 2) }
	local walk: buffer = front.real.world.walk

	local places: { number } = {}
	local marked: { number } = {}
	local askCount: number = Wire.asks(reader, places)
	local markCount: number = Wire.marks(reader, marked)
	local asked: number, took: number = 1, 1

	while asked <= askCount or took <= markCount do
		local mark: boolean = took <= markCount and (asked > askCount or marked[took] < places[asked])
		local place: number
		if mark then
			place = marked[took]
			took += 1
		else
			place = places[asked]
			asked += 1
		end

		local slot: number = buffer.readu16(walk, place * 2)
		if mark ~= marks(front.model, viewer, slot) then
			local sent: string = mark and "a mark" or "an ask"
			error(`{key.Name}'s ask about slot {slot} came back as {sent}, against the rule for a mark`)
		elseif mark then
			front.marked += 1
		elseif (front.model.quiet[key] or {})[slot] then
			front.quietAsks += 1
		end

		ports.isHidden(viewer, slot)
	end

	local kind: number = Wire.nextEvent(reader)
	while kind ~= 0 do
		if kind == Wire.SEND then
			ports.send(keys, reader.block)
		elseif kind == Wire.RELAYED then
			ports.relayed(keys, #keys, reader.tap, reader.block)
		elseif kind == Wire.HEARD then
			ports.heard(keys, #keys, reader.sequence)
			for _, recipient: any in keys do
				front.heard[recipient] = reader.sequence
			end
		elseif kind == Wire.WITHHELD then
			ports.sendWithheld(watchers, reader.block)
		else
			ports.withheld(keys[1], reader.tap, reader.block)
		end

		kind = Wire.nextEvent(reader)
	end

	if reader.failed == reader.place then
		error(reader.failure, 0)
	end
end

--[[
    The front's part in place of its Turn, over a Turn of a VM of its own
    whose world the front fills
--]]

function Front.new(model: Model): Front
	local real: any = Environment.load(TURN)
	local front: Front

	local stub: { [string]: any } = {
		world = real.world,
		KIND_CODES = real.KIND_CODES,
		SENT = real.SENT,
		OWN = real.OWN,
		WITHHELD = real.WITHHELD,
	}

	--[[
	    Starts the real Turn on the relay's ports, then the stand-in pool on
	    the relay's settings
	--]]

	function stub.start(settings: any, ports: any)
		front.ports = ports
		real.start(settings, ports)
		front.pool = StandIn.new(WORKERS, "RelayWorkers", nil, settings)
	end

	--[[
	    Begins the real Turn's run, keeping its header and tuning for the
	    shared hand-in
	--]]

	function stub.begin(run: number, tick: number, elapsed: number, wire: number, tuning: any)
		real.begin(run, tick, elapsed, wire, tuning)
		front.tuning = tuning
		front.header.run = run
		front.header.tick = tick
		front.header.elapsed = elapsed
		front.header.wire = wire
	end

	--[[
	    Keeps the run's count of walk places for the shared hand-in
	--]]

	function stub.file(count: number)
		front.header.places = count
	end

	--[[
	    Dispatches the run's viewers to the workers
	--]]

	function stub.ready(viewers: { any })
		dispatch(front, viewers)
	end

	--[[
	    Whether a watcher watches its target, from the answer of its target's
	    worker, refusing a latest other than the one its dispatch handed
	--]]

	function stub.watch(viewer: any, target: any, latest: number): boolean?
		local index: number = front.index[viewer]
		if latest ~= front.expected[index] then
			error(
				`The front's latest for {viewer.key.Name} was {latest}, where its dispatch handed {front.expected[index]}`
			)
		end

		local from: { number }? = front.answerFrom[index]
		local watched: boolean? = nil
		if from then
			watched = front.Wire.watched(front.readers[from[1]], from[2])
		end

		if watched and front.watching[viewer.key] ~= target then
			front.watching[viewer.key] = target
		end

		return watched
	end

	--[[
	    Replays a viewer's turn from its worker's results
	--]]

	function stub.turn(viewer: any, back: number?)
		replay(front, viewer, back)
	end

	--[[
	    Queues a shot near a slot for a key's worker
	--]]

	function stub.shotNear(key: any, slot: number, through: number)
		if front.copies[key] then
			queue(front, front.homes[key], front.Wire.SHOT_NEAR, key, slot, through)
		end
	end

	--[[
	    Each call that reveals again changes the kinds a copy keeps at the
	    call, as it changes the view's
	--]]

	function stub.reveal(key: any, slot: number)
		local copy: any = front.copies[key]
		if copy then
			buffer.writeu8(copy.kinds, slot, buffer.readu8(real.world.kinds, slot))
			queue(front, front.homes[key], front.Wire.REVEAL, key, slot, 0)
		end
	end

	--[[
	    Brings the kind of every slot a key's copy has sent level with the
	    world's, and queues the reveal for the key's worker
	--]]

	function stub.revealAll(key: any, floor: number)
		local copy: any = front.copies[key]
		if copy then
			for _, slot: number in copy.tracked do
				if bit32.btest(buffer.readu16(copy.flags, slot * 2), real.SENT) then
					buffer.writeu8(copy.kinds, slot, buffer.readu8(real.world.kinds, slot))
				end
			end

			queue(front, front.homes[key], front.Wire.REVEAL_ALL, key, 0, floor)
		end
	end

	--[[
	    Makes a key's view where it has none, and queues its render distance
	    for its worker
	--]]

	function stub.setDistance(key: any, distance: number)
		made(front, key)
		queue(front, front.homes[key], front.Wire.SET_DISTANCE, key, 0, distance)
	end

	--[[
	    A key keeps its id once given, so a view a worker failed to drop
	    would come back to it when the key rejoins
	--]]

	function stub.remove(key: any)
		if front.ids[key] then
			for worker: number = 1, WORKERS do
				queue(front, worker, front.Wire.REMOVE, key, 0, 0)
			end
		end

		local home: number? = front.homes[key]
		if home then
			front.views[home] -= 1
			front.homes[key] = nil
		end

		front.copies[key] = nil
		front.heard[key] = nil
		front.watching[key] = nil
	end

	--[[
	    A key's copy, which the results keep level with its worker's view
	--]]

	function stub.view(key: any): any
		return front.copies[key]
	end

	--[[
	    Every key's copy, by its key
	--]]

	function stub.views(): any
		return front.copies
	end

	--[[
	    The four counts summed over every worker's results so far
	--]]

	function stub.counts(): (number, number, number, number)
		return front.totals[1], front.totals[2], front.totals[3], front.totals[4]
	end

	front = {
		real = real,
		stub = stub,
		overrides = { [TURN_PATH] = stub },
		Wire = nil,
		Taps = nil,
		pool = nil,
		ports = nil,
		homes = {},
		pinned = {},
		views = table.create(WORKERS, 0),
		ids = {},
		keys = {},
		nextId = 0,
		copies = {},
		stale = {},
		resent = 0,
		calls = {},
		queued = {},
		heard = {},
		watching = {},
		header = { run = 0, tick = 0, elapsed = 0, wire = 0, places = 0 },
		tuning = nil,
		snapshot = {
			lookVersions = buffer.create(SLOTS * 2),
			lookLives = buffer.create(SLOTS),
			invisible = buffer.create(SLOTS),
			heldVersions = buffer.create(SLOTS * 2),
		},
		readers = {},
		round = 0,
		totals = { 0, 0, 0, 0 },
		index = {},
		expected = {},
		answerFrom = {},
		placeOf = {},
		observed = {},
		model = model,
		turned = table.create(WORKERS, 0),
		marked = 0,
		quietAsks = 0,
	} :: any

	return front
end

return Front
