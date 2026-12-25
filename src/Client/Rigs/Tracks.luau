--[[
    The rig pool's tracks: a rig's loaded at its first draw, the layer every
    simulation step, the head turn it draws, the markers read and told to
    each callback, and the track speed every rig plays at
--]]

--!strict
local Tracks = {}

local RunService = game:GetService("RunService")

local Animate = require(script.Parent.Animate)
local Types = require(script.Parent.Parent.Config.Types.Rigs)

type Animated = Animate.Animated
type Entry = Types.Entry
type Marker = Types.Marker
type Rigs = Types.Rigs
type Settings = Types.Settings

-- Runs where a callback's error was raised, so its warning keeps the callback's stack
local function warnFailure(message: any)
	warn(`A marker callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`)
end

-- The aim, lean and head layer and the planted legs of one rig, if it is drawn. A frozen rig shows its tracks' own pose
local function layer(entry: Entry, dt: number?)
	local animated: Animated? = entry.animated
	if animated and entry.drawn and not entry.frozen then
		Animate.layer(animated, dt)
	end
end

--[[
    Turns a slot's rig's head by its head offset on top of its aim, drawn
    within lod.full from its next pose, a yaw and pitch of 0 for none

    @ headYaw | radians, already held to the head cone, turning as a facing
    does, and then the pitch, up positive
--]]

function Tracks.turn(self: Rigs, slot: number, headYaw: number, headPitch: number)
	local entry: Entry = self:_entry(slot, "turn")
	entry.headYaw = headYaw
	entry.headPitch = headPitch
end

--[[
    Loads a rig's tracks at its first draw, its switches waiting for the
    frame's end under perFrame.switches, starts the layer the first time
    any rig is drawn, and connects the markers of every animation whose
    names are read, reading the rest
--]]

function Tracks._animate(self: Rigs, entry: Entry): Animated
	local settings: Settings = self._settings
	local animated: Animated = Animate.load(
		entry.rig,
		entry.joints,
		settings.animations,
		self._places,
		function (marker: string, value: string)
			self:_publish(entry, marker, value)
		end
	)
	local smoothing: index<Settings, "smoothing"> = settings.smoothing
	animated.idleFeet = smoothing and smoothing.idleFeet
	animated.waits = self._switches.cap ~= nil
	entry.animated = animated

	-- Disconnected by destroy
	if not self._layering then
		self._layering = RunService.PreSimulation:Connect(function (dt: number)
			self:_layer(dt)
		end)
	end

	for state: string in animated.tracks do
		local animation: Animation = settings.animations[state]
		local id: string = animation.AnimationId
		local names: { string }? = self._markers[id]

		if names then
			Animate.watch(animated, state, names)
		elseif not self._reading[id] then
			self:_read(id, animation)
		end
	end

	return animated
end

--[[
    Reads an animation's marker names on a thread of its own, then connects
    them on every rig loaded by then. The engine's read ends the thread, by
    answering or by erroring, and a pool destroyed meanwhile drops it
--]]

function Tracks._read(self: Rigs, id: string, animation: Animation)
	self._reading[id] = true

	task.spawn(function ()
		local read: boolean, result: any = pcall(Animate.markers, animation)
		if self._destroyed then
			return
		end

		local names: { string } = {}
		if read then
			names = result
		else
			warn(`Tread raises no markers of {id}, since its clip could not be read: {result}`)
		end
		self._markers[id] = names

		for _, entry: Entry in self._rigs do
			local animated: Animated? = entry.animated
			if animated then
				for state: string in animated.tracks do
					if self._settings.animations[state].AnimationId == id then
						Animate.watch(animated, state, names)
					end
				end
			end
		end
	end)
end

-- The aim, lean and head layer and the planted legs of every drawn rig, the copy's included, at each simulation step
function Tracks._layer(self: Rigs, dt: number?)
	for _, entry: Entry in self._slots do
		layer(entry, dt)
	end

	local copy: Entry? = self._copy
	if copy then
		layer(copy, dt)
	end
end

--[[
    Tells every marker callback of a marker a rig reached, with the slot it
    is drawn for. Each runs under its own xpcall, so one that throws is
    warned with its stack and never stops the others
--]]

function Tracks._publish(self: Rigs, entry: Entry, marker: string, value: string)
	local slot: number? = entry.slot
	-- A stopped track can still have a queued marker when its rig is checked out for a new slot.
	if slot == nil or not entry.drawn or entry.frozen or entry.dying or entry.body then
		return
	end

	-- A copy, so a callback connected mid-fire waits for the next marker and one disconnected mid-fire is skipped
	for token: { nil }, callback: Marker in table.clone(self._listeners) do
		if self._listeners[token] then
			xpcall(callback, warnFailure, slot, marker, value)
		end
	end
end

--[[
    Sets every rig's track speed, a share of each track's authored speed,
    on the rigs drawn now and on every pose after, the first-person copy's
    included: 0 holds each rig's pose where it is, as a paused clip's
    rigs hold, and 1 plays each track as it was authored. A dying rig
    keeps holding its pose until its ragdoll starts, and a frozen one
    until its next pose
--]]

function Tracks.setSpeed(self: Rigs, speed: number)
	if type(speed) ~= "number" or not (speed >= 0 and speed < math.huge) then
		error(`Rigs.setSpeed takes a finite speed of 0 or more, not {speed}`, 2)
	end

	self._speed = speed

	for _, entry: Entry in self._slots do
		local animated: Animated? = entry.animated
		if animated and not entry.dying and not entry.frozen then
			Animate.speed(animated, speed)
		end
	end

	local copy: Entry? = self._copy
	local copied: Animated? = copy and copy.animated
	if copied then
		Animate.speed(copied, speed)
	end
end

--[[
    Calls back on every animation marker a drawn rig's track reaches, with
    its slot, the marker's name and its value. Returns the closure that
    disconnects the callback
--]]

function Tracks.onMarker(self: Rigs, callback: Marker): () -> ()
	if type(callback) ~= "function" then
		error(`Rigs.onMarker takes a function, not a {typeof(callback)}`, 2)
	end

	local token: { nil } = {}
	self._listeners[token] = callback

	-- Cleanup
	return function ()
		self._listeners[token] = nil
	end
end

return Tracks
