--[[
    A look that changes while the one before it rode a block not yet
    acknowledged waits for its own block's acknowledgment: that older one
    arriving after the newer block is lost leaves the newest look to repeat
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local BODY_AT: vector = vector.create(5, 0, 0)
local SETTLE_RUNS: number = 2 -- The reveal's run and the run its acknowledgment clears it on
local LAG: number = 1 -- Runs an acknowledgment takes once the looks start changing

-- The looks the body wears in turn: the first with its reveal, the next two a run apart
local FIRST: { [string]: any } = { head = 1 }
local SECOND: { [string]: any } = { head = 2 }
local THIRD: { [string]: any } = { head = 3 }

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS)
	local harness: any = Harness.new()
	local client: any = harness:viewer("Viewer")
	local body: number = harness:spawn("Player", BODY_AT)

	Harness.Relay.setLook(body, FIRST)
	harness:runs(SETTLE_RUNS)

	if not Harness.Relay.isSent(client.viewer.key, body) then
		return false, `Slot {body} is not sent after {SETTLE_RUNS} runs`
	end

	-- The second look rides a block whose acknowledgment is still out when the third look comes
	client.lag = LAG
	Harness.Relay.setLook(body, SECOND)
	harness:run()

	local second: string = harness:pack("slot", SECOND)
	local entry: any = Harness.find(client.seen.looks, body)
	if entry == nil or entry.look ~= second then
		return false, "The second look rode no block its client read"
	end

	-- The third look's block is lost, and the second's acknowledgment arrives after it
	client.lose = 1
	Harness.Relay.setLook(body, THIRD)
	harness:run()

	if client.seen.lost ~= 1 then
		return false, `The run with the third look lost {client.seen.lost} blocks, not 1`
	end

	harness:run()

	local third: string = harness:pack("slot", THIRD)
	entry = Harness.find(client.seen.looks, body)
	if entry == nil or entry.look ~= third then
		return false, "The second look's acknowledgment cleared the third, so the third never repeated"
	end

	return true, nil
end
