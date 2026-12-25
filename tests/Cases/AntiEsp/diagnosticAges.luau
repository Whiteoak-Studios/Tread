--[[
    The dev window separates current-round player pairs by their last test,
    samples through a held round and forgets ages across lives and windows
--]]

--!strict
local Environment = require("../../Environment")

local GLOBALS: string = "tests/Fixtures/Environment/Globals.luau"
local STARVED: number = 0 -- A slice without time for a single test
local DISTANCES: { number } = { 50, 400, 600 } -- One near player and two far players with the example's radius

return function (): (boolean, string | nil)
	local globals: any = Environment.load(GLOBALS)
	local server: any = globals.game:GetService("ReplicatedStorage").Packages.Tread.Server
	local fixtures: any = globals.game:GetService("ServerScriptService").Fixtures
	local Harness: any = globals.require(fixtures.AntiEsp.Harness)
	local Diagnostics: any = globals.require(server.Diagnostics)
	local Store: any = globals.require(server.Store)
	local Anti: any = Harness.AntiEsp
	local harness: any = Harness.new(nil, Harness.clock().read)
	local _, viewer: any = harness:player("Viewer", vector.zero)
	local targets: { number } = {}
	for _, distance: number in DISTANCES do
		table.insert(targets, harness:body("Player", vector.create(0, 0, -distance)))
	end

	local now: number = 0
	Store.clock = function (): number
		return now
	end

	-- Ask all three on each round, including a round without a test
	local function round(at: number, budget: number?)
		now = at
		harness:slice(now, budget)
		for _, slot: number in targets do
			Anti.isHidden(viewer, slot)
		end
	end

	Diagnostics.sample()
	if next(Diagnostics.finish()) ~= nil then
		return false, "A disabled window gave a report"
	end

	Diagnostics.start()
	round(0, STARVED)
	Diagnostics.sample()

	-- All three hidden at 0 s. Starve them to 200 ms, past the example's 150 ms fail-open
	harness.wall = Harness.solid
	round(0)
	for _, at: number in { 0.025, 0.05, 0.1, 0.2 } do
		round(at, STARVED)
		Diagnostics.sample()
	end

	-- Clear at 250 ms, blocked inside the 1 s hold at 750 ms, no further tests while a relay round is out
	harness.wall = Harness.open
	round(0.25)
	harness.wall = Harness.solid
	round(0.75)
	Diagnostics.sample()
	Anti.hold()
	now = 1
	Diagnostics.sample()
	now = 4
	Diagnostics.sample()
	Anti.release()

	-- A new generation has no age. Leave the others unasked in the new round
	harness:reborn(targets[1])
	harness:slice(now, STARVED)
	Anti.isHidden(viewer, targets[1])
	Diagnostics.sample()

	local read: { [string]: number } = Diagnostics.finish()
	if read.samples ~= 9 or read.uncheckedSamples ~= 4 then
		return false, `Got {read.samples} samples and {read.uncheckedSamples} unknown ages, expected 9 and 4`
	elseif read.holdSamples ~= 9 or read.holds ~= 3 or read.failOpenSamples ~= 3 or read.failOpens ~= 3 then
		return false, "Repeated samples of a held pair changed a test or transition count"
	end

	for copies: number, band: string in { "Near", "Far" } do
		local hidden: string = `hidden{band}`
		local visible: string = `visible{band}`
		if
			read[`{hidden}Count`] ~= 3 * copies
			or read[`{hidden}P50`] ~= 50
			or read[`{hidden}P95`] ~= 100
			or read[`{hidden}P99`] ~= 100
			or read[`{hidden}Max`] ~= 100
			or read[`{hidden}Overflow`] ~= 0
		then
			return false, `{hidden} lost one of the 25, 50 and 100 ms ages`
		elseif
			read[`{visible}Count`] ~= 4 * copies
			or read[`{visible}P50`] ~= 200
			or read[`{visible}P95`] ~= 2000
			or read[`{visible}P99`] ~= 2000
			or read[`{visible}Max`] ~= 3250
			or read[`{visible}Overflow`] ~= copies
		then
			return false, `{visible} lost one of the 0, 200, 250 and 3250 ms ages or clipped the maximum`
		end
	end

	Diagnostics.start()
	round(4.2, STARVED)
	Diagnostics.sample()
	local nextRead: any = Diagnostics.finish()
	if nextRead.failOpens ~= 1 or nextRead.uncheckedSamples ~= 3 or nextRead.visibleNearCount ~= 0 then
		return false, "A never-tested pair that failed open was given a check age or the window inherited counts"
	end

	-- A serial viewer has opened the new round, but the worker has yet to hand in its asks. A second
	-- serial viewer left out of the new round must not be brought back with the worker.
	local relay: any = globals.require(server.Relay.Store)
	local worker: any = harness:viewer("Worker")
	local absent: any = harness:viewer("Absent")
	relay.homes[worker.key] = 1
	Diagnostics.start()
	round(5, STARVED)
	Anti.isHidden(worker, targets[2])
	Anti.isHidden(absent, targets[3])
	now = 5.01
	harness:slice(now, STARVED)
	Anti.isHidden(viewer, targets[1])
	Anti.hold()
	Diagnostics.sample()
	Anti.isHidden(worker, targets[2])
	Anti.release()
	Diagnostics.sample()
	local mixed: any = Diagnostics.finish()
	if mixed.uncheckedSamples ~= 4 or mixed.pendingWorkerSamples ~= 1 then
		return false, `Mixed round counted {mixed.uncheckedSamples} pairs, {mixed.pendingWorkerSamples} pending`
	end

	return true, nil
end
