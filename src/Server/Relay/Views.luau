--[[
    The split of a run's viewers to where their views live: each to the
    in-process Turn's list or its worker's, and a watcher of a worker's view
    to that worker too, where its watch runs
--]]

--!strict
--!native
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Relay)

type Caps = Types.Caps
type Dispatch = Types.Dispatch
type Key = Types.Key
type Viewer = Types.Viewer
type Worker = Types.Worker

local Watching: { [Key]: Key } = Store.watching
local Hosts: { Worker } = Store.hosts
local Homes: { [Key]: number } = Store.homes
local Dispatch: Dispatch = Store.dispatch
local InProcess: { Viewer } = Store.inProcess
local Caps: Caps = Store.caps

local trim: <T>(list: { T }, count: number) -> () = Store.trim

local Views = {}

--[[
    Hands each viewer to its home's list, the in-process Turn's or its
    worker's, and a watcher of a worker's view to that worker too, where its
    watch runs, with what the front's loops would work out for it. A worker
    viewer the run's budget leaves goes to no list. Gives whether any viewer
    went to a worker
--]]

function Views.split(viewers: { Viewer }): boolean
	local homes: { number } = Dispatch.homes
	local places: { number } = Dispatch.places
	local targets: { number } = Dispatch.targets
	local ordinals: { number } = Dispatch.ordinals
	local starting: { boolean } = Dispatch.starting
	local returning: { boolean } = Dispatch.returning
	local budgeted: boolean = Caps.running ~= nil

	for _, host: Worker in Hosts do
		host.count = 0
		host.watchers = 0
	end

	local inProcess: number = 0
	local any: boolean = false

	for index: number, viewer: Viewer in viewers do
		local key: Key = viewer.key
		local target: Key? = viewer.target
		local home: number? = Homes[key]
		if home == nil then
			error("A relay viewer was handed to its home before its view was homed")
		end

		homes[index] = home
		Dispatch.watched[index] = target or false
		targets[index] = 0
		starting[index] = false
		returning[index] = false

		if home == 0 then
			inProcess += 1
			InProcess[inProcess] = viewer
		elseif budgeted and Caps.away[key] then
			continue
		else
			local host: Worker = Hosts[home]
			host.count += 1
			host.list[host.count] = viewer
			host.places[host.count] = index
			places[index] = host.count
			any = true

			if target ~= nil then
				host.watchers += 1
			else
				returning[index] = Watching[key] ~= nil
			end
		end

		-- Its watch runs where its target's view is, at its place among the watchers handed there
		if target ~= nil then
			local targetHome: number? = Homes[target]
			if targetHome ~= nil and targetHome ~= 0 then
				local host: Worker = Hosts[targetHome]
				if targetHome ~= home then
					host.count += 1
					host.list[host.count] = viewer
					host.places[host.count] = index
					host.watchers += 1
				end

				targets[index] = targetHome
				ordinals[index] = host.watchers
				starting[index] = Watching[key] ~= target
				any = true
			elseif targetHome == 0 and home ~= 0 then
				inProcess += 1
				InProcess[inProcess] = viewer
			end
		end
	end

	-- Each list cut to this run's, so a viewer that left is held nowhere
	trim(InProcess, inProcess)
	for _, host: Worker in Hosts do
		trim(host.list, host.count)
	end

	return any
end

return Views
