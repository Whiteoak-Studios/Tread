--[[
    Anchored makes a Part named, sized and placed as given in the parent
    given, anchored and touching nothing, colliding and queried each as
    asked, and gives the part back
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

local SIZE: any = roblox.Vector3.new(4, 8, 2)
local AT: any = roblox.CFrame.new(10, 20, 30) * roblox.CFrame.Angles(0, math.pi / 2, 0) -- Turned, so a dropped turn shows
local CLOSE: number = 1e-4 -- Studs or unit-vector lengths a float's rounding may leave

-- Each part made: its name, whether it collides and whether it is queried, each pair different
type Made = { name: string, canCollide: boolean, canQuery: boolean }

local MADE: { Made } = {
	{ name = "Wall", canCollide = false, canQuery = true },
	{ name = "Floor", canCollide = true, canQuery = false },
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local Anchored: any = loaded.require(server.Functions.Anchored)
	local parent: any = roblox.Instance.new("Folder")

	for _, made: Made in MADE do
		local part: any = Anchored(made.name, SIZE, AT, made.canCollide, made.canQuery, parent)
		local placed: boolean = (part.CFrame.Position - AT.Position).Magnitude < CLOSE
			and (part.CFrame.LookVector - AT.LookVector).Magnitude < CLOSE

		if part.ClassName ~= "Part" or part.Name ~= made.name or part.Parent ~= parent then
			return false,
				`Anchored made a {part.ClassName} named {part.Name}, not a Part named {made.name} in the parent`
		elseif part.Anchored ~= true or part.CanTouch ~= false then
			return false, `{made.name} was anchored {part.Anchored} and touched {part.CanTouch}, not true and false`
		elseif part.CanCollide ~= made.canCollide or part.CanQuery ~= made.canQuery then
			return false,
				`{made.name} collided {part.CanCollide} and was queried {part.CanQuery}, not {made.canCollide} and {made.canQuery}`
		elseif (part.Size - SIZE).Magnitude > CLOSE or not placed then
			return false, `{made.name} stood {part.Size} at {part.CFrame}, not {SIZE} at {AT}`
		end
	end

	if #parent:GetChildren() ~= #MADE then
		return false, `The parent held {#parent:GetChildren()} parts, not {#MADE}`
	end

	return true, nil
end
