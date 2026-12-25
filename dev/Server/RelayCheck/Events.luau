--[[
    A plan's events in both copies: the bodies hidden from each viewer, what
    changes before a run, and the calls into both copies' relays in copy B's
    window after it
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local BUSY: number = require(ServerScriptService.Server.Config.RelayCheck).busy
local NEAR: number = require(ServerScriptService.Server.Config.RelayCheck).near
local FAR: number = require(ServerScriptService.Server.Config.RelayCheck).far
local LOOK: { [string]: number } = require(ServerScriptService.Server.Config.RelayCheck).look
local OTHER_LOOK: { [string]: number } = require(ServerScriptService.Server.Config.RelayCheck).otherLook
local HELD: { [string]: number } = require(ServerScriptService.Server.Config.RelayCheck).held

local Types = require(ServerScriptService.Server.Config.Types.RelayCheck)

type Side = Types.Side
type Step = Types.Step
type Check = Types.Check

local Events = {}

-- Hides a share of the other seats' bodies from each viewer, and shows the rest
function Events.shuffle(check: Check)
	for _, viewer: any in check.seated do
		for _, other: any in check.seated do
			if other ~= viewer and other.slot ~= nil then
				check.hidden[viewer.key][other.slot] = check.random() < check.layout.hidden
			end
		end
	end
end

-- One call into both copies, counted by the relay member it calls
local function call(check: Check, member: string, ...: any)
	check.summary.calls[member] = (check.summary.calls[member] or 0) + 1
	for _, side: Side in check.sides do
		side.copy.Relay[member](...)
	end
end

-- An event before its run: what the states, the anti-ESP stand-in and the viewer list hold changes
function Events.before(check: Check, step: Step)
	local viewer: any = check.seated[step.seat]
	local event: string = step.event

	if event == "held" then
		check.states[viewer.slot].held = table.clone(HELD)
	elseif event == "busy" then
		check.traffic[viewer.key] = BUSY
	elseif event == "calm" then
		check.traffic[viewer.key] = nil
	elseif event == "death" then
		check.states[viewer.slot] = nil
		for _, side: Side in check.sides do
			side.copy.Slots.release(viewer.slot)
		end

		viewer.slot = nil
	elseif event == "rejoin" then
		check.clients[viewer.key] = { newest = 0, received = {} }
		viewer.acknowledged = 0
		viewer.received = 0
		table.insert(check.viewers, viewer)
	elseif event == "watch" then
		viewer.target = check.seated[step.other :: number].key
	elseif event == "unwatch" then
		viewer.target = nil
	else
		error(`The layout's event {event} is none the check makes before a run`)
	end
end

-- A call between runs, inside copy B's window, into both copies alike
function Events.after(check: Check, step: Step)
	local viewer: any = check.seated[step.seat]
	local event: string = step.event

	if event == "look" then
		call(check, "setLook", viewer.slot, LOOK)
	elseif event == "otherLook" then
		call(check, "setLook", viewer.slot, OTHER_LOOK)
	elseif event == "invisible" then
		call(check, "setInvisible", viewer.slot, true)
	elseif event == "visible" then
		call(check, "setInvisible", viewer.slot, false)
	elseif event == "reveal" then
		call(check, "reveal", viewer.slot)
	elseif event == "shotNear" then
		call(check, "shotNear", viewer.key, check.seated[step.other :: number].slot)
	elseif event == "near" then
		call(check, "setDistance", viewer.key, NEAR)
	elseif event == "far" then
		call(check, "setDistance", viewer.key, FAR)
	elseif event == "revealAll" then
		call(check, "revealAll", viewer.key)
	elseif event == "leave" then
		call(check, "remove", viewer.key)

		local index: number? = table.find(check.viewers, viewer)
		if index then
			table.remove(check.viewers, index)
		end
	else
		error(`The layout's event {event} is no call the check makes between runs`)
	end
end

return Events
