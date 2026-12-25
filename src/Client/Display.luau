--[[
    What this screen draws, as a game reads and sets it: the eye it views
    from, a rig's recoil kick, the render time and distance remote
    characters are drawn at and to, and the owner's own body shown
--]]

--!strict
local Display = {}

local ClientTypes = require(script.Parent.Config.Types.Client)
local Engine = require(script.Parent.Parent.Step.Engine)
local FirstPerson = require(script.Parent.Rigs.FirstPerson)
local Interpolate = require(script.Parent.Interpolate)
local Math = require(script.Parent.Parent.Step.Math)
local PlaybackTypes = require(script.Parent.Config.Types.Playback)
local Types = require(script.Parent.Parent.Types)

type Part = FirstPerson.Part
type Playback = PlaybackTypes.Playback
type Self = ClientTypes.Client
type Slot = Types.Slot

--- The cleared eye and look of what the client views: a playback's
--- target as its last render drew it, a spectated target's from its feed,
--- drawn between its last two states and looking along its newest
--- command's look, else the owner's own body as drawn this frame, or where
--- the eye was last drawn while there is none. It gives what the frame
--- found, with no cast of its own, so every call between two frames gives
--- the same answer. Tread draws each frame in a render step just ahead of
--- Camera priority, so a camera bound at Camera priority or later, or
--- connected to PreRender, reads this frame's eye.
--- @method getEye
--- @within Client
--- @return Vector3 -- The cleared eye
--- @return Vector3 -- The look, a unit vector

function Display.getEye(self: Self): (Vector3, Vector3)
	local playback: Playback? = self._playback
	if playback then
		local eye: vector, look: vector = playback:eye()

		return Engine.toVector3(eye), Engine.toVector3(look)
	end

	return Engine.toVector3(self._eye), Engine.toVector3(self._look)
end

--- Kicks another character's drawn rig with a cosmetic recoil, as for each
--- of its gunshots the game hears: the pitch and yaw are added to the
--- rig's drawn aim within lod.aim and ease back to nothing over the
--- duration, and a kick landing on one still easing adds to it. Nothing is
--- sent, so the kick reaches no other client and no hit test. It does
--- nothing for a slot with no rig drawn or for the local player's own,
--- and errors on a value that is not a finite number or a duration not
--- above 0.
--- @method kick
--- @within Client
--- @param slot Slot -- The character's slot, as the spawn handed it
--- @param pitch number -- Radians, up positive
--- @param yaw number -- Radians off its facing, turning as a facing does
--- @param duration number -- Seconds it eases back over

function Display.kick(self: Self, slot: Slot, pitch: number, yaw: number, duration: number)
	if type(slot) ~= "table" then
		error(`client:kick takes the Slot a spawn handed, not a {typeof(slot)}`, 2)
	elseif not (Math.finite(pitch) and Math.finite(yaw) and Math.finite(duration)) then
		error(`client:kick takes a finite pitch, yaw and duration, not {pitch}, {yaw} and {duration}`, 2)
	elseif duration <= 0 then
		error(`client:kick takes a duration above 0 seconds, not {duration}`, 2)
	end

	-- A table naming the slot that its spawn didn't hand, as from a life before, finds no rig of its own, and the pool
	-- refuses a rig out of Workspace and the local player's own
	local id: number = slot.id
	if self._rigged[id] == slot then
		self._rigs:kick(id, pitch, yaw, duration)
	end
end

--- The render time remote characters are drawn at, in relay ticks with its
--- fraction, which a game stamps on a shot. Inside the sample it is the
--- render time of the frame being drawn, the same frame whose delay the
--- command's Move reports.
--- @method getRenderTime
--- @within Client
--- @return number -- Relay ticks

function Display.getRenderTime(self: Self): number
	return Interpolate.renderTime()
end

--- Sets how far, in studs, this client draws characters and is sent
--- them, as from a settings menu. It starts at the device class's
--- drawDistance, and the server holds what it is sent to its own
--- relevancy.leave. The server hears it once the handshake passes and
--- again on each call, and drops the calls that come faster than the
--- server settings' rates.view allows, so a game sets it once the player
--- applies the setting. It errors on anything that is not a finite number
--- above 0.
--- @method setRenderDistance
--- @within Client
--- @param studs number -- The render distance

function Display.setRenderDistance(self: Self, studs: number)
	if not Math.positive(studs) then
		error(`client:setRenderDistance takes a finite number of studs above 0, not {studs}`, 2)
	end

	self._renderDistance = studs
	self._rigs:setDrawDistance(studs)

	if self._verified then
		self:_announce()
	end
end

--- Shows or hides part of the local player's own body on their own
--- screen: "arms" both arms of the first-person copy, upper arm, lower arm
--- and hand, "chest" its upper torso, "copy" the whole copy, and "rig" the
--- world rig other players see, hidden here until the game shows it, for a
--- camera that leaves the eye. While the client spectates, the target's
--- world rig takes the "rig" setting too. The copy's head always stays out
--- of view. Each setting holds from one body to the next, so a view the
--- game set stays through a respawn.
--- @method showBody
--- @within Client
--- @param part "arms" | "chest" | "copy" | "rig" -- What to show or hide
--- @param shown boolean -- Whether it shows

function Display.showBody(self: Self, part: Part, shown: boolean)
	local problem: string? = FirstPerson.refuse(part, shown)
	if problem then
		error(`client:showBody {problem}`, 2)
	end

	self._rigs:show(part, shown)
end

return Display
