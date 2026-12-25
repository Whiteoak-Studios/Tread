--[[
    An owner the server puts in Noclip or Downed, or sets a field on that
    the rules read, is corrected once, by the state that carries the change,
    and predicts every command after it as the server steps it
--]]

--!strict
local Harness = require("../../Fixtures/Predict/Harness")

local CRAWL: number = 2 -- The cap the rules give a downed or a revived body, studs a second
local PITCH: number = 0.5 -- Radians above level the body looks the whole way
local LEAD_FRAMES: number = 4 -- Commands predicted before the change reaches the owner
local CHANGED: number = 2 -- The command whose state carries it
local TICKS: number = 40 -- Commands after it, each held to the server's own state
local DEPTH: number = 2 -- The queue depth each OwnerState gives, inside the band

local EXACT: { [string]: number } = { Ground = 0, Air = 0, Swim = 0, Ladder = 0, Rider = 0, Mantle = 0 }

--[[
    The game's rules: a downed body crawls, and so does one whose server-set
    field says it is being revived. Nothing else is capped
--]]

local function rules(step: any, _: any): number
	return (step.posture == "Downed" or step.fields.beingRevived) and CRAWL or math.huge
end

--[[
    Forward held with a look above level, the game's fields at rest
--]]

local function input(command: any, _: number)
	command.forward = 1
	command.pitch = PITCH
	command.fields.slot = 0
	command.fields.shots = {}
end

--[[
    Hands a walking owner the server's state with one field changed, then
    the server's state for each command after it. Gives back the rig, the
    changed state and the last one, and why the owner was not corrected
    exactly once, or nil

    @ block | the state's own table that holds the field, nil for the state
--]]

local function change(field: string, value: any, block: string?): (any, any, any, string?)
	local rig: any = Harness.new({ tolerances = EXACT, rules = rules })
	rig.input = input
	rig.spawn()
	rig.frames(LEAD_FRAMES)

	local server: any = rig.twin(CHANGED)
	local holder: any = block and server[block] or server
	holder[field] = value
	local changed: any = rig.copy(server)
	rig.Predict.receive(rig.owner(server, DEPTH))

	local corrected: number = #rig.corrections
	if corrected ~= 1 then
		return rig, changed, server, `The state that made the {field} {value} raised {corrected} corrections, not one`
	end

	for number: number = CHANGED + 1, CHANGED + TICKS do
		rig.frames(1)
		rig.step(server, number, number)
		rig.Predict.receive(rig.owner(server, DEPTH))

		if #rig.corrections ~= corrected then
			return rig, changed, server, `The state for command {number}, {field} still {value}, raised a correction`
		end
	end

	return rig, changed, server, nil
end

--[[
    Why an owner whose changed field leaves it to crawl was not corrected
    exactly once, or did not cross the ground at the rules' cap, or nil
--]]

local function crawl(field: string, value: any, block: string?): string?
	local rig: any, slowed: any, crawled: any, uneven: string? = change(field, value, block)
	if uneven then
		return uneven
	end

	local speed: number = vector.magnitude(crawled.position - slowed.position) / (TICKS * rig.delta)
	if crawled.mode ~= "Ground" or math.abs(speed - CRAWL) > 2 * rig.Constants.VELOCITY_QUANTUM then
		return `Its {field} {value}, the body ended in {crawled.mode} having moved {speed} studs a second, not {CRAWL}`
	end

	return nil
end

return function (): (boolean, string | nil)
	local rig: any, lifted: any, flown: any, uneven: string? = change("moveMode", "Noclip")
	if uneven then
		return false, uneven
	end

	-- Each tick's rounding moves a position by half a quantum at most
	local drift: number = TICKS * rig.Constants.POSITION_QUANTUM
	local rise: number = flown.position.y - lifted.position.y
	local climb: number = rig.world.settings.walk * math.sin(PITCH) * TICKS * rig.delta
	if flown.grounded or math.abs(rise - climb) > drift then
		return false,
			`In Noclip the body rose {rise} off the floor, grounded {flown.grounded}, where its look climbs {climb}`
	end

	local failure: string? = crawl("posture", "Downed") or crawl("beingRevived", true, "fields")
	if failure then
		return false, failure
	end

	return true, nil
end
