--[[
    One Teleported tells each connected teleport callback once, with the
    facing in radians; one that throws is warned with its stack and the rest
    still run, a disconnected one is skipped, a callback that is no function
    is refused, and a client its handshake refused tells none
--]]

--!strict
local Handle = require("../../Fixtures/Client/Handle")

local HEARING: number = 3 -- Callbacks that write down the facing, beside the one that throws
local QUARTER_STEPS: number = 16384 -- A quarter turn of OwnerState's 65,536 steps, a look along -X
local QUARTER: number = math.pi / 2
local BACK_STEPS: number = 49152 -- Three quarters, a look along +X, which the client gives as 3π/2, never -π/2
local BACK: number = 3 * math.pi / 2
local CLOSE: number = 1e-9 -- Radians a facing may sit off the turn its steps make, a double's rounding
local WORD: number = 2 ^ 32 -- The values the shared table's hash holds
local THROWN: string = "This teleport callback throws on purpose, to show the others still run"
local WARNING: string = "A client callback threw, and the other callbacks still ran"

-- Why a callback's facings aren't the one given, or nil when they are
local function wrong(facings: { number }, facing: number): string?
	if #facings ~= 1 then
		return `heard {#facings} Teleported, not one`
	elseif math.abs(facings[1] - facing) > CLOSE then
		return `heard {facings[1]} radians, not {facing}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local rig: any = Handle.new()
	local handle: any = rig.handle

	-- The client module's own environment holds the warn its callbacks' warnings go through
	local warned: { string } = {}
	local scope: any = getfenv(rig.Client.start)
	scope.warn = function (text: string)
		table.insert(warned, text)
	end

	rig.handshake()

	local thrown: number = 0
	local stopThrowing: () -> () = handle:onTeleported(function (_: number)
		thrown += 1
		error(THROWN)
	end)

	local heard: { { number } } = {}
	local stops: { () -> () } = {}
	for index: number = 1, HEARING do
		heard[index] = {}
		stops[index] = handle:onTeleported(function (facing: number)
			table.insert(heard[index], facing)
		end)
	end

	rig.send("Teleported", QUARTER_STEPS)

	if thrown ~= 1 then
		return false, `The throwing callback ran {thrown} times for one Teleported, not once`
	end

	for index: number = 1, HEARING do
		local why: string? = wrong(heard[index], QUARTER)
		if why then
			return false, `Callback {index} {why}`
		end
	end

	local found: number = 0
	for _, text: string in warned do
		if string.find(text, WARNING, 1, true) == 1 and string.find(text, THROWN, 1, true) then
			found += 1
		end
	end

	if found ~= 1 then
		return false, `The throwing callback was warned {found} times, not once with its stack`
	end

	-- The thrower and the first writer disconnected, the next Teleported reaches the other writers alone
	stopThrowing()
	stops[1]()
	rig.send("Teleported", BACK_STEPS)

	if thrown ~= 1 or #heard[1] ~= 1 then
		return false, "A disconnected teleport callback still heard a Teleported"
	end

	for index: number = 2, HEARING do
		if #heard[index] ~= 2 then
			return false, `Callback {index} heard {#heard[index]} Teleported in all, not two`
		end

		local why: string? = wrong({ heard[index][2] }, BACK)
		if why then
			return false, `Callback {index} after the disconnects {why}`
		end
	end

	local refused: boolean, reason: any = pcall(handle.onTeleported, handle, 5)
	if refused then
		return false, "client:onTeleported took a number as its callback"
	elseif not string.find(tostring(reason), "client:onTeleported takes a function", 1, true) then
		return false, `client:onTeleported refused a number as "{reason}"`
	end

	-- A client whose handshake failed stops for good, and a Teleported after it tells nothing
	local stopped: any = Handle.new()
	local Config: any = stopped.globals.require(stopped.tread.Config)
	local late: { number } = {}
	stopped.handle:onTeleported(function (facing: number)
		table.insert(late, facing)
	end)

	stopped.handshake((Config.hash(stopped.shared) + 1) % WORD)
	stopped.send("Teleported", QUARTER_STEPS)

	if stopped.kicked() == nil then
		return false, "The wrong hash never stopped the second client, so the case proved nothing of it"
	elseif #late ~= 0 then
		return false, `A client its handshake refused told {#late} Teleported`
	end

	return true, nil
end
