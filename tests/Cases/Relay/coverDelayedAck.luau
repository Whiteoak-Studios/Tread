--[[
    An old record acknowledgment cannot discharge a hide. An acknowledgment
    for that hide cannot discharge the next full reveal, which supplies the
    first base of the new stretch even when its predecessor arrives late.
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local AT: vector = vector.create(10, 0, 0)

return function (): (boolean, string?)
	local Harness: any = Environment.load(HARNESS)
	local rig: any = Harness.new(true, function (_: any, server: any)
		server.relay = { changes = true, past = false }
	end)
	local client: any = rig:viewer("Viewer")
	local slot: number = rig:spawn("Player", AT)

	-- Replace the harness's acknowledgments with the ones selected here.
	local function run(sequence: number): any
		client.viewer.acknowledged = sequence
		client.viewer.received = 0
		rig:run()
		return client.seen
	end

	local first: number = run(0).sequences[1]
	rig:hide(client, slot, true)
	client.lose = 1
	local missing: any = run(0)
	if missing.lost ~= 1 then
		return false, "The first hide did not take the loss path"
	end

	local retry: any = run(first)
	local hide: number = retry.sequences[1]
	if Harness.count(retry.hides, slot) ~= 1 or #retry.records ~= 0 then
		return false, "An old reveal acknowledgment stopped the hide retry or let motion through"
	end

	rig:hide(client, slot, false)
	rig.states[slot].position = AT * 2
	local fresh: any = run(0)
	local reveal: number = fresh.sequences[1]
	local repeated: any = run(hide)
	for _, seen: any in { fresh, repeated } do
		if Harness.count(seen.reveals, slot) ~= 1 or Harness.count(seen.records, slot) ~= 1 then
			return false, "The hide acknowledgment cleared the new reveal"
		elseif #seen.changes ~= 0 or #seen.pasts[1].ages ~= 0 or seen.records[1].position ~= AT * 2 then
			return false, "A repeat used history or a change before the fresh reveal was acknowledged"
		end
	end

	rig.states[slot].position += vector.create(0.25, 0, 0)
	local after: any = run(reveal)
	local change: any = Harness.find(after.changes, slot)
	if #after.reveals ~= 0 or not change or change.base ~= 2 then
		return false, "The first change failed to use the fresh base two ticks back"
	end

	return true, nil
end
