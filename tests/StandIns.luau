--[[
    The signals Lune's Instances lack, stood in for every environment: each
    RunService's Heartbeat on Lune's scheduler, and each Instance's
    DescendantAdded, DescendantRemoving and AncestryChanged
--]]

--!strict
local roblox = require("@lune/roblox")
local task = require("@lune/task")

local FRAME: number = 1 / 60 -- Seconds between the fake Heartbeat's frames
local HEARTBEAT_LIMIT: number = 60 -- Real seconds one Heartbeat keeps firing, past the longest a case may run

type Connection = { Disconnect: (self: Connection) -> () }

--[[
    One of an Instance's signals, which Lune's Instances lack: Connect as
    the engine's, Fire for a case to raise it, and Connected for a case to
    read how many connections it holds
--]]

type Signal = {
	Connect: (self: Signal, callback: (...any) -> ()) -> Connection,
	Fire: (self: Signal, ...any) -> (),
	Connected: (self: Signal) -> number,
}

type Heartbeat = {
	Connect: (self: Heartbeat, callback: (delta: number) -> ()) -> Connection,
	Wait: (self: Heartbeat) -> number,
}

-- Each environment's Heartbeat by its RunService, held for the run so the getter is handed the instance stored
-- Whiteoak TODO: this holds every environment's RunService until the run ends; key it by an attribute id on the
-- RunService, so a finished environment can be collected, once a run's memory shows the cost
local Heartbeats: { [any]: Heartbeat } = {}

-- Each Instance's stand-in signals by the signal's name, held for the run so the getter is handed the instance stored
local Signals: { [string]: { [any]: Signal } } = { DescendantAdded = {}, DescendantRemoving = {}, AncestryChanged = {} }

local StandIns = {}

-- Lune's RunService has no signals, so each environment's answers Heartbeat with a fake of its own
roblox.implementProperty("RunService", "Heartbeat", function (runService: any): Heartbeat
	return Heartbeats[runService]
end)

--[[
    A signal that calls every callback connected to it when a case fires
    it, each disconnected one left out
--]]

local function signal(): Signal
	local callbacks: { [{ nil }]: (...any) -> () } = {}

	return {
		Connect = function (_: Signal, callback: (...any) -> ()): Connection
			local token: { nil } = {}
			callbacks[token] = callback

			return {
				Disconnect = function (_: Connection)
					callbacks[token] = nil
				end,
			}
		end,

		Fire = function (_: Signal, ...: any)
			for _, callback: (...any) -> () in table.clone(callbacks) do
				callback(...)
			end
		end,

		Connected = function (_: Signal): number
			local count: number = 0
			for _ in callbacks do
				count += 1
			end

			return count
		end,
	}
end

-- Lune's Instances have no signals, so each one's DescendantAdded, DescendantRemoving and AncestryChanged answer a
-- stand-in of its own
for name: string, held: { [any]: Signal } in Signals do
	roblox.implementProperty("Instance", name, function (instance: any): Signal
		local found: Signal? = held[instance]
		if found == nil then
			found = signal()
			held[instance] = found
		end

		return found :: Signal
	end)
end

--[[
    A Heartbeat on Lune's scheduler for Promise's timers: one thread fires
    every connection on a thread of its own once a frame, until the last
    one disconnects or the limit passes with one still connected
--]]

local function heartbeat(): Heartbeat
	local callbacks: { [{ nil }]: (delta: number) -> () } = {}
	local running: boolean = false

	local function pump()
		local deadline: number = os.clock() + HEARTBEAT_LIMIT

		while next(callbacks) ~= nil and os.clock() < deadline do
			local delta: number = task.wait(FRAME)

			-- A copy, so a callback that disconnects another mid-frame skips none and runs no disconnected one
			for token: { nil }, callback: (delta: number) -> () in table.clone(callbacks) do
				if callbacks[token] then
					task.spawn(callback, delta)
				end
			end
		end

		running = false

		if next(callbacks) ~= nil then
			warn(`The fake Heartbeat stopped after {HEARTBEAT_LIMIT} s with a connection still made`)
		end
	end

	return {
		Connect = function (_: Heartbeat, callback: (delta: number) -> ()): Connection
			local token: { nil } = {}
			callbacks[token] = callback

			if not running then
				running = true
				task.spawn(pump)
			end

			return {
				Disconnect = function (_: Connection)
					callbacks[token] = nil
				end,
			}
		end,

		Wait = function (_: Heartbeat): number
			return task.wait(FRAME)
		end,
	}
end

--[[
    Gives an environment's RunService a Heartbeat of its own, which Promise's
    timers run on, held until the run ends
--]]

function StandIns.add(runService: any)
	Heartbeats[runService] = heartbeat()
end

return StandIns
