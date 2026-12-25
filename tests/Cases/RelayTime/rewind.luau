--[[
    A claim across the wire wrap stays on the command's continuous clock.
    An out-of-band fallback, an accepted claim clipped at its reach, and a
    geometric sample read each test a separate part of the rewind.
--]]

--!strict
local Environment = require("../../Environment")
local RelayTime = require("../../Trials/RelayTime")

local WIRE: number = 2 ^ 16
local SLOT: number = 3
local HISTORY: string = "src/Server/History.luau"
local EXAMPLE: string = "tests/Fixtures/Config/Example.luau"
local STATE: string = "src/Step/State.luau"
local CLOSE: number = 1e-8
local HALF: number = 0.5
local OLD: number = 4 -- Ticks outside the expected time
local STEP_X: number = 0.5 -- Studs per simulation step

local function claims(rates: RelayTime.Rates): (boolean, string | nil)
	local History: any = Environment.load(HISTORY)
	local Example: any = Environment.load(EXAMPLE)
	local settings: any = Example.server()
	local shared: any = Example.shared()
	shared.rates = rates
	History.start(shared, settings)

	local state: any = Environment.load(STATE).new()
	local oldest: number = WIRE + 1 - rates.relay
	for index: number = oldest, WIRE + 1 do
		state.position = vector.create((RelayTime.step(rates, index) - RelayTime.step(rates, oldest)) * STEP_X, 0, 0)
		History.write(SLOT, index, state, 0)
	end

	local tick: number = RelayTime.step(rates, WIRE + 1)
	local now: number = tick * rates.relay / rates.simulation
	local lag: number = settings.rewind.delayMin
	local expected: number = now - lag * rates.relay
	local claim: number = expected - HALF
	local time: number, inside: boolean, offset: number = History.rewindFor(tick, 0, 0, 0, lag, claim % WIRE)
	if not inside or math.abs(offset + HALF) > CLOSE or math.abs(time - claim) > CLOSE then
		return false, `A valid wrapped claim became {time}, inside {inside}, offset {offset}`
	end

	local hit: any = History.sampleAt(SLOT, RelayTime.index(rates, time))
	local x: number = (claim * rates.simulation / rates.relay - RelayTime.step(rates, oldest)) * STEP_X
	if not hit or math.abs(hit.position.x - x) > 1e-5 then
		return false, `The adjusted read missed the target at {x}`
	end

	local fallback: number, accepted: boolean, errorTicks: number =
		History.rewindFor(tick, 0, 0, 0, lag, (expected - OLD) % WIRE)
	if accepted or math.abs(fallback - expected) > CLOSE or math.abs(errorTicks + OLD) > CLOSE then
		return false, `An out-of-band claim became {fallback}, inside {accepted}, offset {errorTicks}`
	end

	local cap: number = settings.rewind.ceiling
	local earliest: number = now - cap * rates.relay
	local clipped: number, valid: boolean, distance: number =
		History.rewindFor(tick, cap - lag, 0, 0, lag, (earliest - HALF) % WIRE)
	local reach: number =
		math.min(cap * rates.relay, (settings.rewind.rttCap + lag) * rates.relay + settings.rewind.extra)
	if not valid or math.abs(distance + HALF) > CLOSE or math.abs(clipped - (now - reach)) > CLOSE then
		return false, `A valid claim past reach became {clipped}, inside {valid}, offset {distance}`
	end

	-- Maximal wait and delay put the reach past half a second. The absolute ceiling must win.
	local wait: number = shared.ticks.queueWait
	local delay: number = settings.rewind.delayMax
	local trip: number = cap - delay - wait / rates.simulation
	History.sendLag(HALF / rates.relay)
	local limited: number, acceptedAtCap: boolean =
		History.rewindFor(tick, trip, 0, wait, delay, (earliest - HALF) % WIRE)
	if not acceptedAtCap or math.abs(limited - earliest) > CLOSE then
		return false, `The ceiling left a claim at {limited} instead of {earliest}`
	end

	local first: number = RelayTime.at(rates, oldest)
	if History.sampleAt(SLOT, RelayTime.index(rates, first - CLOSE)) or not History.sampleAt(SLOT, oldest) then
		return false, "The oldest sample or its expiry moved"
	end

	return true, nil
end

return function (): (boolean, string | nil)
	for _, rates: RelayTime.Rates in RelayTime.rates do
		local pass: boolean, reason: string? = claims(rates)
		if not pass then
			return false, `{rates.simulation}/{rates.relay} {reason}`
		end
	end

	return true, nil
end
