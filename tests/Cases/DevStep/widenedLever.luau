--[[
    The widened aim's lever is session 3's, live and alone, read and set
    through anti-ESP's own seam, flipped only by its name, never by its
    session's flip, and put back off by restore
--]]

--!strict
local Step = require("../../Fixtures/DevStep/Step")

local NAME: string = "widenedAim"
local OFF: string = "widenedAim (session 3, live) off"
local ON: string = "widenedAim (session 3, live) on"

-- Each half drives and gives a figure
local function answer(_: string, _: string?): (boolean, string, { [string]: number }?)
	return true, "drove and cleaned up", { skipped = 1 }
end

-- Each state a flip found, by name, in name order
local function foundOf(states: { [string]: boolean }): string
	local found: { string } = {}
	for name: string, state: boolean in states do
		table.insert(found, `{name} {state}`)
	end

	table.sort(found)

	return table.concat(found, ",")
end

return function (): (boolean, string | nil)
	local mounted: Step.Mounted = Step.load(answer)
	local Levers: any = mounted.Levers
	local AntiEsp: any = mounted.AntiEsp

	-- 1) The lever: session 3's, live, alone, read and set through the widened aim's own seam, off as the server starts
	local lever: any = nil
	for _, listed: any in Levers.list do
		if listed.name == NAME then
			lever = listed
		end
	end

	local started: string = Levers.line()
	local at: number = string.find(started, OFF, 1, true) or 0 -- Where the line names it, 0 for nowhere
	if lever == nil then
		return false, `No lever is named {NAME}`
	elseif lever.session ~= 3 or lever.live ~= true or lever.alone ~= true then
		return false, `{NAME} is session {lever.session}, live {lever.live} and alone {lever.alone}`
	elseif lever.get ~= AntiEsp.widenedOn or lever.set ~= AntiEsp.useWidened then
		return false, `{NAME} is not read and set through AntiEsp.widenedOn and AntiEsp.useWidened`
	elseif AntiEsp.widenedOn() or at == 0 then
		return false, `The levers started as:\n{started}`
	end

	-- 2) Session 3's flip on, with no name, sets its other levers and leaves the widened aim off
	local states: { [string]: boolean }, refused: { string } = Levers.flip(3, true)
	if states[NAME] ~= nil or AntiEsp.widenedOn() then
		return false, `Session 3's flip on set {NAME}, which it leaves alone`
	elseif #refused > 0 then
		return false, `Session 3's flip on refused {table.concat(refused, ", ")}`
	end

	Levers.restore(states)

	-- 3) By its name: the widened aim alone on, every other lever in the line as it was, and restore puts it back off
	states, refused = Levers.flip(3, true, NAME)
	local now: string = Levers.line()
	local expected: string = `{string.sub(started, 1, at - 1)}{ON}{string.sub(started, at + #OFF)}`
	if foundOf(states) ~= `{NAME} false` or #refused > 0 then
		return false, `The flip by name found {foundOf(states)} and refused {table.concat(refused, ", ")}`
	elseif not AntiEsp.widenedOn() then
		return false, "The flip by name left the side points at their true places"
	elseif now ~= expected then
		return false, `After the flip by name the line read:\n{now}\nnot:\n{expected}`
	end

	local unrestored: { string } = Levers.restore(states)
	if AntiEsp.widenedOn() or #unrestored > 0 then
		return false, `After restore the side points were widened {AntiEsp.widenedOn()}, refusing {#unrestored}`
	elseif Levers.line() ~= started then
		return false, `After restore the line read:\n{Levers.line()}\nnot:\n{started}`
	end

	return true, nil
end
