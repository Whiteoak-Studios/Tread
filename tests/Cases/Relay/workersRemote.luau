--[[
    On two stand-in workers, each worker's Remote loads none of the front's
    files, times its run's own parts in their order, and carries a tap's
    bytes only on a turn whose recipients a sink observes
--]]

--!strict
local Environment = require("../../Environment")
local Layouts = require("../../Fixtures/Relay/Layouts")
local StandIn = require("../../Fixtures/Relay/StandIn")

local REMOTE: string = "src/Server/Relay/Remote.luau" -- The path StandIn loads each worker's Remote by
local REMOTE_INIT: string = "src/Server/Relay/Remote/init.luau" -- Whose clock reads alone move the stand-in clock
local WIRE: string = "src/Server/Relay/Wire.luau"
local RELAY: string = "src/Server/Relay/" -- The front's files, but for the folders a worker shares with it
local POOL: string = "src/Server/RelayWorkers/" -- The pool's, which only the front loads
local WORKERS: number = 2
local RUNS: number = 4
local RELAYED_BYTES: number = 3 -- Wire's event kind for a tap carrying bytes of its own, read back as RELAYED
local OBSERVED_X: number = 0 -- Where the observed viewer stands, which tells its hands from the other's
local OTHER_AT: vector = vector.create(20, 0, 0)
local TARGET_AT: vector = vector.create(0, 0, -20)
local STRIDE: number = 0.1 -- Studs the target moves a run, so every turn has a record to send

-- The relay folders a worker's Remote loads, which the front loads too
local SHARED: { string } = {
	"src/Server/Relay/Remote/",
	"src/Server/Relay/Turn/",
	"src/Server/Relay/Wire/",
	"src/Server/Relay/Config/",
}

-- Files every worker loads, so the trace is seen to reach its loads
local CORE: { string } = { REMOTE_INIT, "src/Server/Relay/Turn/init.luau", "src/Server/Relay/Wire/init.luau" }

-- A worker run's own parts, in the order Remote.run times them
local RUN_PARTS: { string } = { "unpack", "bodies", "grid", "ready", "turns", "views", "pack" }

-- What the case reads of the rounds: each round's ids of observed turn viewers, the rounds sent this run, and taps
type Seen = {
	observed: { [number]: { [number]: boolean } },
	sent: { { worker: number, round: number } },
	bytes: number, -- Observed turns' taps, each carrying bytes
	plain: number, -- Unobserved turns' taps, each carrying none
	problem: string?,
}

--[[
    Lune's os with a clock that moves on only at Remote's own reads, the nth
    by n - 1 seconds, so each part a run times reads a second more than the
    part before it, whatever its turns read
--]]

local function standInOs(): any
	local reads: number = 0
	local now: number = 0
	local stood: any = table.clone(os)

	stood.clock = function (): number
		local source: string = debug.info(2, "s")
		if string.find(source, REMOTE_INIT, 1, true) then
			now += reads
			reads += 1
		end

		return now
	end

	return stood
end

--[[
    Why a path a worker loaded is one of the front's, or nil
--]]

local function frontFile(path: string): string?
	if string.find(path, POOL, 1, true) == 1 then
		return `A worker's Remote loaded the pool's {path}`
	elseif string.find(path, RELAY, 1, true) ~= 1 then
		return nil
	end

	for _, folder: string in SHARED do
		if string.find(path, folder, 1, true) == 1 then
			return nil
		end
	end

	return `A worker's Remote loaded the front's {path}`
end

--[[
    Reads one result's taps, each turn's by whether a sink observes its
    viewer, keeping the first that carried bytes it shouldn't or none
    where it should
--]]

local function readTaps(Wire: any, reader: any, result: buffer, observed: { [number]: boolean }, seen: Seen)
	Wire.open(reader, result)
	while Wire.nextTurn(reader) do
		local watched: boolean = observed[reader.recipients[1]] == true

		-- The reader hands both kinds on as RELAYED, so each event's kind is read from its byte first
		while reader._left > 0 do
			local raw: number = buffer.readu8(reader.data, reader._event)
			Wire.nextEvent(reader)

			if raw == RELAYED_BYTES and watched then
				seen.bytes += 1
			elseif raw == Wire.RELAYED and not watched then
				seen.plain += 1
			elseif (raw == RELAYED_BYTES or raw == Wire.RELAYED) and seen.problem == nil then
				local carried: string = raw == RELAYED_BYTES and "carried bytes" or "carried none"
				seen.problem =
					`A tap on viewer {reader.recipients[1]}'s turn {carried}, where a sink observes it {watched}`
			end
		end
	end
end

return function (): (boolean, string | nil)
	local Wire: any = Environment.load(WIRE)
	local reader: any = Wire.reader(buffer.create(0))
	local loads: { string } = {}
	local seen: Seen = { observed = {}, sent = {}, bytes = 0, plain = 0, problem = nil }

	-- The stand-in pool with each worker's Remote on the stand-in clock and traced, and its rounds read once in
	local pool: any = {}

	--[[
	    Builds a stand-in pool whose Remotes load on the stand-in clock with
	    each file they load kept, whose send keeps each round's observed turn
	    viewers, and whose deliver reads each round's taps once it lands
	--]]

	function pool.new(count: number, name: string, remote: any, settings: any): any
		local load: any = Environment.load
		Environment.load = function (path: string, overrides: { [string]: any }?): any
			if path ~= REMOTE then
				return load(path, overrides)
			end

			return load(path, overrides, {
				globals = { os = standInOs() },
				loaded = function (loaded: string)
					table.insert(loads, loaded)
				end,
			})
		end

		local made: boolean, built: any = pcall(StandIn.new, count, name, remote, settings)
		Environment.load = load
		if not made then
			error(built, 0)
		end

		local send: any = built.send
		local deliver: any = built.deliver
		local hands: { any } = {}

		built.send = function (self: any, worker: number, round: number, shared: buffer, own: buffer)
			local observed: { [number]: boolean } = {}
			for index: number = 1, Wire.readOwn(own, hands) do
				local hand: any = hands[index]
				if hand.target == nil and hand.position.x == OBSERVED_X then
					observed[hand.id] = true
				end
			end

			seen.observed[worker * 2 ^ 16 + round] = observed
			table.insert(seen.sent, { worker = worker, round = round })
			send(self, worker, round, shared, own)
		end

		built.deliver = function (self: any)
			deliver(self)
			for _, sent: { worker: number, round: number } in seen.sent do
				local result: buffer? = self:landed(sent.worker, sent.round)
				if result then
					readTaps(Wire, reader, result, seen.observed[sent.worker * 2 ^ 16 + sent.round], seen)
				end
			end

			table.clear(seen.sent)
		end

		return built
	end

	local Harness: any = Layouts.harness(pool)
	local harness: any = Harness.new(nil, function (_: any, server: any)
		server.relay = table.clone(server.relay or {})
		server.relay.clocks = true
	end, WORKERS)

	for _, path: string in loads do
		local why: string? = frontFile(path)
		if why then
			return false, why
		end
	end

	for _, path: string in CORE do
		if not table.find(loads, path) then
			return false, `No worker's Remote loaded {path}, so the trace missed its loads`
		end
	end

	local observed: any = harness:viewer("Observed")
	observed.viewer.position = vector.create(OBSERVED_X, 0, 0)
	harness:viewer("Other").viewer.position = OTHER_AT

	local target: number = harness:spawn("Player", TARGET_AT)
	local stop: () -> () = Harness.Taps.observe(observed.viewer.key, function (_: number, _: buffer) end)

	for run: number = 1, RUNS do
		harness.states[target].position += vector.create(run % 2 == 0 and -STRIDE or STRIDE, 0, 0)
		harness:run()

		for worker: number = 1, WORKERS do
			local _, _, clocks: buffer? = harness.pool:times(worker)
			if clocks == nil then
				stop()

				return false, `Run {run}'s worker {worker} gave no clocks`
			end

			local first: number = buffer.readf64(clocks, Wire.CLOCK_AT[RUN_PARTS[1]])
			for index: number, part: string in RUN_PARTS do
				local seconds: number = buffer.readf64(clocks, Wire.CLOCK_AT[part])
				if first < 1 or seconds ~= first + index - 1 then
					stop()

					return false,
						`Run {run}'s worker {worker} timed {part} at {seconds} s, where its place gives {first + index - 1} s`
				end
			end
		end
	end

	stop()

	if seen.problem then
		return false, seen.problem
	elseif seen.bytes == 0 or seen.plain == 0 then
		return false, `The runs gave {seen.bytes} observed taps with bytes and {seen.plain} other taps without`
	end

	return true, nil
end
