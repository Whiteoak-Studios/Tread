--[[
    The pool is handed the relay's own Remote module to run on its workers,
    and the calls kept while a round is out run in call order once it is
    in: the later of two render distances is the one an in-process view keeps
--]]

--!strict
local Layouts = require("../../Fixtures/Relay/Layouts")
local StandIn = require("../../Fixtures/Relay/StandIn")

local REMOTE: string = "Packages.Tread.Server.Relay.Remote" -- Where the relay's own Remote is mounted
local MODULE: string = "ModuleScript"
local WORKERS: number = 1
local NEAREST: number = 4 -- The first distance kept is the leave radius over this, the second over FARTHER
local FARTHER: number = 2

return function (): (boolean, string | nil)
	local handed: any = nil
	local pool: any = {}

	--[[
	    A StandIn pool, keeping the Remote the relay hands it
	--]]

	function pool.new(count: number, name: string, remote: any, settings: any): any
		handed = remote

		return StandIn.new(count, name, remote, settings)
	end

	local Harness: any = Layouts.harness(pool)
	local harness: any = Harness.new(nil, nil, WORKERS)
	local Relay: any = Harness.Relay

	if typeof(handed) ~= "Instance" or handed.ClassName ~= MODULE then
		return false, `The pool was handed {typeof(handed)} {handed}, not the Remote ModuleScript`
	end

	local name: string = handed:GetFullName()
	if string.sub(name, -#REMOTE) ~= REMOTE then
		return false, `The pool was handed {name}, not the relay's own {REMOTE}`
	end

	-- One view on the worker, so each run sends a round out, and one made in process after the workers are off
	harness:viewer("OnWorker")
	harness:run()
	Relay.useWorkers(false)

	local key: any = harness:viewer("InProcess").viewer.key
	harness:run()

	local view: any = Harness.Turn.view(key)
	if view == nil then
		return false, "The viewer made with the workers off has no in-process view"
	end

	local leave: number = view.distance
	harness.tick += 1
	Relay.run(harness.tick, harness.viewers, harness.states, harness.commands, harness.platforms)
	Relay.setDistance(key, leave / NEAREST)
	Relay.setDistance(key, leave / FARTHER)

	if view.distance ~= leave then
		return false, `A render distance set while the round was out reached the view at once, as {view.distance}`
	end

	harness.pool:deliver()
	if not Relay.finish() then
		return false, "The round was still out after its pool delivered it"
	end

	if view.distance ~= leave / FARTHER then
		return false, `After the round came in the view kept {view.distance}, not the later call's {leave / FARTHER}`
	end

	return true, nil
end
