--[[
    A staff scenario's waits on its testbed, each a Promise ending on a
    deadline of its own: the next Heartbeat, a condition or a count of
    ticks, a check on relay ticks, and a teleport's landing
--]]

--!strict
local Waits = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Promise: any = require(Packages.Promise)
local Tread = require(Packages.Tread)

local Commands = require(Packages.Tread.Server.Commands)
local Connections = require(Packages.Tread.Server.Connections)

local Fleet = require(ServerScriptService.Server.Bots.Fleet)
local Types = require(script.Parent.Parent.Config.Types.Testbed)

local HEARTBEAT: number = require(ServerScriptService.Server.Config.Staff).waits.heartbeat
local HEARD: number = require(ServerScriptService.Server.Config.Staff).waits.heard
local SLACK: number = require(ServerScriptService.Server.Config.Staff).waits.slack

type Landing = Types.Landing
type Rates = Types.Rates
type Snapshot = Types.Snapshot
type Testbed = Types.Testbed

-- A Promise of the next Heartbeat, which a scenario waits for after building its parts and before casting at them
function Waits.heartbeat(self: Testbed): any
	return Promise.fromEvent(RunService.Heartbeat):timeout(HEARTBEAT, `waited {HEARTBEAT} s for a Heartbeat`)
end

-- The relay tick a simulation tick starts, nil for one that starts none
local function relayOf(rates: Rates, tick: number): number?
	local relayTick: number = math.floor(tick * rates.relay / rates.simulation)
	if relayTick == math.floor((tick - 1) * rates.relay / rates.simulation) then
		return nil
	end

	return relayTick
end

--[[
    A Promise run on every tick once the bots have sent, after the step,
    the history and the relay, handing each the tick and a resolve. A throw
    rejects it, and it stops listening once it settles or is cancelled
--]]

function Waits._ticking(self: Testbed, each: (tick: number, resolve: (...any) -> ()) -> ()): any
	local stops: { () -> () } = {}
	local settled: boolean = false

	return Promise.new(function (resolve: (...any) -> (), reject: (...any) -> (), onCancel: (() -> ()) -> boolean)
		local function finish(...: any)
			settled = true
			resolve(...)
		end

		local stop: () -> () = Fleet.onTick(function (tick: number)
			if settled then
				return
			end

			local ran: boolean, failure: any = pcall(each, tick, finish)
			if not ran then
				settled = true
				reject(failure)
			end
		end)

		table.insert(stops, stop)
		self:own(stop)

		-- A timeout cancels it, and nothing it runs may act after that
		onCancel(function ()
			settled = true
			stop()
		end)
	end):finally(function ()
		for _, stop: () -> () in stops do
			stop()
		end
	end)
end

--[[
    A Promise of the first tick on which done holds, read once a tick after
    the step, the history and the relay, which rejects naming what it
    waited for once its seconds pass
--]]

function Waits.waitFor(self: Testbed, what: string, done: (tick: number) -> boolean, seconds: number): any
	return self:_ticking(function (tick: number, resolve: (...any) -> ())
		if done(tick) then
			resolve(tick)
		end
	end):timeout(seconds, `waited {seconds} s for {what}`)
end

-- A Promise of a count of ticks from now, which rejects once they take past their length at the simulation rate
function Waits.ticks(self: Testbed, count: number): any
	local seen: number = 0

	return self:waitFor(`{count} ticks`, function (_: number): boolean
		seen += 1

		return seen >= count
	end, count / self._rates.simulation + SLACK)
end

--[[
    Runs a check on each of the next count relay ticks, once the relay has
    sent, and resolves with nil when every one passed, or with how many
    failed and the first one's problem
--]]

function Waits.sample(self: Testbed, count: number, check: (relayTick: number) -> string?): any
	local seconds: number = count / self._rates.relay + SLACK
	local seen: number = 0
	local failed: number = 0
	local first: string? = nil

	return self:_ticking(function (tick: number, resolve: (...any) -> ())
		local relayTick: number? = relayOf(self._rates, tick)
		if relayTick == nil then
			return
		end

		seen += 1

		local problem: string? = check(relayTick)
		if problem then
			failed += 1

			if first == nil then
				first = `relay tick {relayTick}: {problem}`
			end
		end

		if seen < count then
			return
		end

		local found: string? = first
		if found then
			resolve(`{failed} of {count} relay ticks failed, the first on {found}`)
		else
			resolve(nil)
		end
	end):timeout(seconds, `waited {seconds} s for {count} relay ticks`)
end

-- What a character's state and its intake hold now, copied out
local function snapshot(character: Tread.Character): Snapshot
	local state: Tread.State = character:getState()
	local connection: Connections.Connection? = Connections.get(character.player)

	local queued: number = 0
	if connection then
		queued = Commands.depth(connection)
	end

	return {
		root = state.root,
		facing = state.facing,
		velocity = state.velocity,
		epoch = state.epoch,
		platform = state.platform,
		queued = queued,
	}
end

--[[
    A Promise of one teleport's Landing: the character read on one tick,
    sent on the next to each CFrame destinations gives for that read, in
    turn, and read again inside onTeleported as it lands, then listened to
    for HEARD ticks more. getState refills once a step, so the read before
    and the landing's read never share a fill. It rejects once its seconds
    pass, and with a call that throws
--]]

function Waits.teleport(
	self: Testbed,
	character: Tread.Character,
	destinations: (before: Snapshot) -> { CFrame },
	seconds: number
): any
	local before: Snapshot? = nil
	local landing: Landing? = nil
	local latest: number = 0 -- The newest tick the bots sent on, so a landing in the next decode is on the one after

	local stopHeard: () -> () = self._server:onTeleported(function (moved: Tread.Character)
		local made: Landing? = landing
		if moved ~= character or not made then
			return
		end

		made.heard += 1
		if made.heard == 1 then
			made.after = snapshot(character)
			made.landed = latest + 1
		end
	end)

	self:own(stopHeard)

	return self:_ticking(function (tick: number, resolve: (...any) -> ())
		latest = tick

		local from: Snapshot? = before
		local made: Landing? = landing
		if not from then
			before = snapshot(character)

			return
		elseif not made then
			local list: { CFrame } = destinations(from)
			if #list == 0 then
				error("testbed:teleport was given no destination")
			end

			for _, at: CFrame in list do
				character:teleport(at)
			end

			landing = { before = from, at = list[#list], scheduled = tick, after = nil, landed = nil, heard = 0 }

			return
		end

		local landed: number? = made.landed
		if landed and tick >= landed + HEARD then
			resolve(made)
		end
	end)
		:finally(stopHeard)
		:timeout(seconds, `waited {seconds} s for {character.player.Name}'s teleport to land`)
end

return Waits
