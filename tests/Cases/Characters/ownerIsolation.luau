--[[
    Corruption after the final step cannot poison other owners or their
    records. The first failure reports the slot once until a clean write.
    Both the regular relay and the early owner pass retry on every tick.
--]]

--!strict
local Rig = require("../../Fixtures/Server/Rig")

local REPORTED: number = -25009.21875

local function run(early: boolean): string?
	local rig: Rig.Rig = Rig.new()
	local server: any = rig:start()
	local tread: any = rig.tread
	local Characters: any = rig:require(tread.Server.Characters)
	local State: any = rig:require(tread.Step.State)
	local Fields: any = rig:require(tread.Codec.Fields)
	local OwnerState: any = rig:require(tread.Codec.OwnerState)
	local Relay: any = rig:require(tread.Server.Relay)
	local network: any = rig:require(tread.Network.Server)
	local limits: any = { lean = rig.shared.step.lean, headCone = rig.shared.step.headCone }
	local layout: any = Fields.compile(rig.shared.fields)
	local bad: any = rig.mock:addBot("First")
	local good: any = rig.mock:addBot("Later")
	local first: any = server:create(bad, rig:at(-12, 0))
	local later: any = server:create(good, rig:at(12, 0))
	local state: any = Characters.stateOf(first)
	local clean: any = State.new()
	local into: any = State.new()
	local sent: { [any]: number } = { [bad] = 0, [good] = 0 }
	local runs: number = 0
	local fault: string? = nil

	network.hooks.beforeSend("Owner", function (key: any, data: buffer): boolean
		OwnerState.read(data, 0, buffer.len(data), into, layout, limits)
		if key == good and (into.position.x ~= 12 or into.tick ~= sent[good] + 1) then
			error("The later owner received partial or stale bytes")
		end
		sent[key] += 1
		return true
	end)

	-- Inject between history and the owner pass, bypassing both placement guards and the step's limits.
	local history: any = Characters.history
	Characters.history = function (tick: number, relayTick: number)
		history(tick, relayTick)
		State.copy(state, clean)
		if fault == "position" then
			state.position = vector.create(0, REPORTED, 0)
		elseif fault == "word" then
			state.jumps = 4
		elseif fault == "block" then
			state.fields.beingRevived = "invalid"
		end
		if early then
			Characters.sendOwners(relayTick)
		end
	end

	local relay: any = Relay.run
	Relay.run = function (tick: number, viewers: { any }, states: any, ...: any)
		if states[later._slot] == nil or (states[first._slot] == nil) ~= (fault ~= nil) then
			error("The relay handed in the wrong set of bodies")
		end
		if #viewers ~= (if fault then 1 else 2) then
			error("The relay handed in the wrong set of viewers")
		end
		relay(tick, viewers, states, ...)
		runs += 1
	end

	local valid: number = 0
	local failures: number = 0
	for tick: number, kind: string in { "position", "position", "", "word", "", "block", "block", "" } do
		if kind == "" then
			fault = nil
			valid += 1
		elseif not fault then
			fault = kind
			failures += 1
		end

		rig:tick(1)
		State.copy(clean, state)
		if sent[good] ~= tick or sent[bad] ~= valid or runs ~= tick then
			return `Tick {tick} saw {sent[good]} healthy and {sent[bad]} retrying owner writes and {runs} relay runs`
		elseif #rig:reportedFor("stage", bad) ~= failures or #rig:reported("stage") ~= failures then
			return `Tick {tick} failed to report just the affected owner once per failure`
		end
	end

	return nil
end

return function (): (boolean, string?)
	local failure: string? = run(false) or run(true)
	return failure == nil, failure
end
