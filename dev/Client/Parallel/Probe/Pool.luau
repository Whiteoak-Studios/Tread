--[[
    The client probes' worker pool and its waits: clones of the worker
    template for as long as a probe needs them, a Heartbeat wait on a check
    or on an event's count, and each worker's samples at an arm's end
--]]

--!strict
local RunService = game:GetService("RunService")

local Lines = require(script.Parent.Parent.Lines)
local ParallelConfig = require(script.Parent.Parent.Parent.Config).parallel
local Work = require(script.Parent.Parent.Work)

-- The Actor every worker is cloned from, which never works itself, and beside which its clones are parented
local Template = script.Parent.Parent.Worker

local READY_WAIT: number = ParallelConfig.readyWait
local RESULT_WAIT: number = ParallelConfig.resultWait

local Pool = {}

--[[
    Waits a Heartbeat at a time until the check passes, giving nil once it
    does, or what stopped the wait: the window closing, or the wait's own
    deadline passing, each naming what it waited for
--]]

function Pool.within(what: string, seconds: number, live: () -> boolean, check: () -> boolean): string?
	local by: number = os.clock() + seconds

	while not check() do
		if not live() then
			return `the window closed while {what}`
		elseif os.clock() >= by then
			return `{what} took past its {seconds} s`
		end

		RunService.Heartbeat:Wait()
	end

	return nil
end

--[[
    Waits a Heartbeat at a time until that many of the counted event have
    fired since it began or its seconds pass, which both end an arm, and
    gives how many fired, or nil once the window closed
--]]

function Pool.counted(counters: SharedTable, event: string, most: number, seconds: number, live: () -> boolean): number?
	local first: number = counters[event]
	local by: number = os.clock() + seconds

	while counters[event] - first < most and os.clock() < by do
		if not live() then
			return nil
		end

		RunService.Heartbeat:Wait()
	end

	return counters[event] - first
end

-- How many of the workers have that attribute set
function Pool.marked(actors: { Actor }, attribute: string): number
	local count: number = 0
	for _, actor: Actor in actors do
		if actor:GetAttribute(attribute) == true then
			count += 1
		end
	end

	return count
end

--[[
    Clones that many workers beside the template, waits for each to bind its
    topics, then runs the body with them. It gives why it stopped short, the
    body's own reason or a throw, nil when it didn't, and destroys every
    clone whatever happened, which ends its script and its callbacks
--]]

function Pool.run(workers: number, live: () -> boolean, body: ({ Actor }) -> string?): string?
	local actors: { Actor } = {}

	local ran: boolean, result: any = pcall(function (): string?
		for index: number = 1, workers do
			local actor: Actor = Template:Clone()
			actor.Name = `Worker{index}`
			actor:SetAttribute(Work.WORKER, index)
			table.insert(actors, actor)

			-- Parented once its index is set, so its script finds it as it starts
			actor.Parent = script.Parent.Parent
		end

		-- A message sent before a worker binds its topics is never taken, so none goes until every one has
		local waited: string? = Pool.within(
			`waiting for {Lines.named(workers)} to bind`,
			READY_WAIT,
			live,
			function (): boolean
				return Pool.marked(actors, Work.BOUND) == workers
			end
		)

		if waited then
			return `{waited}, and {Pool.marked(actors, Work.BOUND)} of {workers} did`
		end

		return body(actors)
	end)

	for _, actor: Actor in actors do
		actor:Destroy()
	end

	if not ran then
		return `it threw: {result}`
	end

	return result
end

--[[
    Ends the workers' arm: each is sent the results table and hands in its
    samples, which this waits for until its own deadline. It gives each
    worker's samples, empty for one that never did, and why it stopped
    short, nil when it didn't
--]]

function Pool.collect(actors: { Actor }, live: () -> boolean): ({ { number } }, string?)
	local results: SharedTable = SharedTable.new()
	for _, actor: Actor in actors do
		actor:SendMessage(Work.STOP, results)
	end

	local waited: string? = Pool.within(
		`waiting for the samples of {Lines.named(#actors)}`,
		RESULT_WAIT,
		live,
		function (): boolean
			for index: number = 1, #actors do
				if results[index] == nil then
					return false
				end
			end

			return true
		end
	)

	local samples: { { number } } = {}
	for index: number = 1, #actors do
		local stored: SharedTable? = results[index]
		local list: { number } = {}

		if stored then
			for at: number = 1, SharedTable.size(stored) do
				list[at] = stored[at]
			end
		end

		samples[index] = list
	end

	return samples, waited
end

return Pool
