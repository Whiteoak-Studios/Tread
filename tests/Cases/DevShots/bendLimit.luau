--[[
    Under the shared table's hitShapes.bend the shooter's own view tests a
    target aiming past it at the limit: a line through the head there
    strikes it, and with no limit the same line misses
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Mount = require("../../Fixtures/DevShots/Mount")

local Vector3: any = roblox.Vector3

local OWN: number = 9
local TARGET: number = 21
local GENERATION: number = 1
local OWNER_TICK: number = 100
local FIRST: number = 100
local SECOND: number = 105
local FEET: vector = vector.create(0, 50, 0)
local AT: vector = vector.create(-30, 50, -40)
local BEND: number = 40 -- Degrees
local STEEP: number = 80 -- Degrees the target aims, up past the limit, which tips its head back along +Z
local SPAN: number = 20 -- Studs the line runs either way across the target

-- What a line across the target's head, tipped back by the limit, strikes while it aims past it
local function struck(bend: number?): (boolean, number?)
	local mounted: Mount.Mounted = Mount.new({ bend = bend })
	local rig: any = mounted.rig
	rig.handshake()
	rig.own(OWN, GENERATION)
	rig.slots({ { slot = TARGET, generation = GENERATION, rig = "A" } })
	rig.owner(rig.body(FEET, 0, OWNER_TICK))

	local record: any = { slot = TARGET, generation = GENERATION, position = AT, yaw = 0, pitch = math.rad(STEEP) }
	rig.relay({
		tick = FIRST,
		reveals = { { slot = TARGET, generation = GENERATION, kind = "Player" } },
		records = { record },
	})
	rig.relay({ tick = SECOND, records = { record } })
	rig.frames(1)

	local pose: any = rig.State.new()
	if not rig.Interpolate.pose(TARGET, pose) then
		return false, nil
	end

	local stand: any = rig.shared.hitShapes.Stand
	local up: number = stand.zones.head.to.Y - stand.waist
	local y: number = pose.position.y + stand.waist + up * math.cos(math.rad(BEND))
	local z: number = pose.position.z + up * math.sin(math.rad(BEND))
	local now: number = rig.handle:getRenderTime()
	local from: any = Vector3.new(pose.position.x - SPAN, y, z)
	local to: any = Vector3.new(pose.position.x + SPAN, y, z)

	return true, mounted.Shots.strike(from, to, now, now)
end

return function (): (boolean, string | nil)
	local drawn: boolean, limited: number? = struck(BEND)
	if not drawn then
		return false, "The target was never drawn"
	elseif limited ~= TARGET then
		return false, `Under a {BEND}° limit, the line through the head there struck {limited}, not slot {TARGET}`
	end

	local _, whole: number? = struck(nil)
	if whole ~= nil then
		return false, `With no limit the same line struck {whole}, so the limit proved nothing`
	end

	return true, nil
end
