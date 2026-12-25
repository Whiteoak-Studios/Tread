--[[
    Checks what every landing of a staff scenario's teleport sets: the feet
    at the destination facing along its look, no velocity, the epoch one on,
    no command left queued, and onTeleported heard once
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Constants = require(Packages.Tread.Constants)

local Types = require(ServerScriptService.Server.Scenarios.Staff.Config.Types.Testbed)

local EPOCHS: number = Constants.EPOCHS
local CLOSE: number = require(ServerScriptService.Server.Config.Staff).close
local FACING: number = require(ServerScriptService.Server.Config.Staff).facing
local TURN: number = 2 * math.pi

type Landing = Types.Landing
type Snapshot = Types.Snapshot

-- The step's facing a CFrame's look gives, along -Z at 0 and -X at a quarter turn
local function facingOf(at: CFrame): number
	local look: Vector3 = at.LookVector

	return math.atan2(-look.X, -look.Z)
end

-- How far one facing lies from another on the shortest arc, from -π to π
local function arc(from: number, to: number): number
	return (to - from + math.pi) % TURN - math.pi
end

return function (name: string, landing: Landing, problems: { string })
	local after: Snapshot? = landing.after
	if not after then
		table.insert(problems, `{name} never landed`)

		return
	end

	local before: Snapshot = landing.before
	local at: CFrame = landing.at
	local off: number = (after.root - at.Position).Magnitude
	local turned: number = math.abs(arc(facingOf(at), after.facing))

	if off > CLOSE then
		table.insert(problems, `{name} landed {off} studs from its destination {at.Position}`)
	end

	if turned > FACING then
		table.insert(problems, `{name} landed facing {turned} radians off its destination's look`)
	end

	if after.velocity.Magnitude > 0 then
		table.insert(problems, `{name} landed moving at {after.velocity}`)
	end

	if after.epoch ~= (before.epoch + 1) % EPOCHS then
		table.insert(problems, `{name}'s epoch went from {before.epoch} to {after.epoch}, not one on`)
	end

	if after.queued > 0 then
		table.insert(problems, `{name} landed with {after.queued} commands still queued`)
	end

	if landing.heard ~= 1 then
		table.insert(problems, `onTeleported heard {name} land {landing.heard} times, not once`)
	end
end
