--[[
    The parallel probes on the client: while a Workspace attribute names a
    window, P6 counts the worker threads this client runs and when their work
    lands, or P8 times a leg bend on workers against the main thread
--]]

--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Player = Players.LocalPlayer

local Network = require(ReplicatedStorage.Shared.Network.Client)

local Lines = require(script.Parent.Lines)
local ParallelConfig = require(script.Parent.Parent.Config).parallel

local Cores = require(script.Cores)
local StandIns = require(script.StandIns)

local CORES_ATTRIBUTE: string = ParallelConfig.attributes.cores
local BEND_ATTRIBUTE: string = ParallelConfig.attributes.bend

-- What a probe measures in its window, giving its clauses so far and what stopped it, nil when nothing did
type Measure = (live: () -> boolean) -> ({ string }, string?)

local Running: boolean = false
local Probing: string? = nil -- The window a probe measures, nil between windows

local Probe = {}

--[[
    Runs a probe in the window of that label, its every wait stopping once
    the attribute no longer names it, and sends its line, unmeasured with
    what stopped it when something did
--]]

local function report(attribute: string, label: string, probe: Measure)
	local function live(): boolean
		return Workspace:GetAttribute(attribute) == label
	end

	local ran: boolean, clauses: any, failure: any = pcall(probe, live)
	if not ran then
		clauses, failure = {}, `it threw: {clauses}`
	end

	Network.clientCost.fire(label, failure == nil, Lines.line(Player.Name, clauses, failure))
end

-- The attribute changed: a label it now holds runs its probe, unless another probe still measures
local function changed(attribute: string, probe: Measure)
	local label: any = Workspace:GetAttribute(attribute)
	if type(label) ~= "string" or Probing then
		return
	end

	Probing = label

	task.spawn(function ()
		local sent: boolean, failure: any = pcall(report, attribute, label, probe)
		Probing = nil

		if not sent then
			warn(`The parallel probe of {label} sent no line: {failure}`)
		end
	end)
end

--[[
    Starts the probes once a client. Its two listeners live for the client
    session, and each window's workers, stand-ins and connections go when
    its probe ends
--]]

function Probe.start()
	if Running then
		error("Probe.start runs once a client, and it has already run", 2)
	end

	Running = true

	Workspace:GetAttributeChangedSignal(CORES_ATTRIBUTE):Connect(function ()
		changed(CORES_ATTRIBUTE, Cores.measure)
	end)

	Workspace:GetAttributeChangedSignal(BEND_ATTRIBUTE):Connect(function ()
		changed(BEND_ATTRIBUTE, StandIns.measure)
	end)
end

return Probe
