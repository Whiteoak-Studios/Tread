--[[
    With relay.clocks on, each part of an in-process turn lands in the ring
    of its own name: a stand-in clock moving a second more at each of Turn's
    reads gives head 1 s, gather 2 s and so on to send's 7 s
--]]

--!strict
local Environment = require("../../Environment")

local HARNESS: string = "tests/Fixtures/Relay/Harness.luau"
local TURN: string = "src/Server/Relay/Turn/" -- The folder whose clock reads alone move the stand-in clock
local BODY_AT: vector = vector.create(5, 0, 0) -- Inside the viewer's range, so its turn has a body to settle
local RUNS: number = 2 -- The rings keep a run once the next begins

-- A turn's parts, in the order Wire.CLOCKS names them first
local TURN_PARTS: { string } = { "head", "gather", "measure", "settle", "schedule", "place", "send" }

--[[
    Lune's os with a clock that moves on only at the reads of Turn's files,
    the nth by n - 1 seconds, so each part a turn times reads a second more
    than the part before it
--]]

local function standInOs(): any
	local reads: number = 0
	local now: number = 0
	local stood: any = table.clone(os)

	stood.clock = function (): number
		local source: string = debug.info(2, "s")
		if string.find(source, TURN, 1, true) then
			now += reads
			reads += 1
		end

		return now
	end

	return stood
end

return function (): (boolean, string | nil)
	local Harness: any = Environment.load(HARNESS, nil, { globals = { os = standInOs() } })
	local harness: any = Harness.new(nil, function (_: any, server: any)
		server.relay = table.clone(server.relay or {})
		server.relay.clocks = true
	end)

	harness:viewer("Viewer")
	harness:spawn("Player", BODY_AT)
	harness:runs(RUNS)

	local rings: { [string]: any } = Harness.Relay.clocks()
	for index: number, part: string in TURN_PARTS do
		local ring: any = rings[part]
		if ring == nil then
			return false, `The relay's clocks kept no ring named {part}`
		elseif ring.last ~= index then
			return false,
				`The first run's {part} read {ring.last} s, where its place among the turn's parts gives {index} s`
		end
	end

	return true, nil
end
