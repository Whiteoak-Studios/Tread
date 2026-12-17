--[[
    FixtureParts builds each piece given into the folder as a Part of the
    piece's name, size and center, turned its tilt in degrees about Z,
    anchored, colliding and queried, and touching nothing
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local Harness = require("../../Fixtures/DevServer/Harness")

local CLOSE: number = 1e-4 -- Studs or unit-vector lengths a float's rounding may leave

-- A piece as the step's fixtures write one, with the Part it must become, its axes worked by hand from a turn of
-- tilt degrees about Z: X goes to (cos, sin, 0) and Y to (-sin, cos, 0)
type Built = {
	piece: { name: string, center: vector, size: vector, tilt: number },
	at: any,
	size: any,
	right: any,
	up: any,
}

local BUILT: { Built } = {
	{
		piece = { name = "Plank", center = vector.create(4, 2, -6), size = vector.create(6, 1, 2), tilt = 0 },
		at = roblox.Vector3.new(4, 2, -6),
		size = roblox.Vector3.new(6, 1, 2),
		right = roblox.Vector3.new(1, 0, 0),
		up = roblox.Vector3.new(0, 1, 0),
	},
	{
		piece = { name = "Ramp", center = vector.create(-10, 3, 8), size = vector.create(8, 2, 4), tilt = 90 },
		at = roblox.Vector3.new(-10, 3, 8),
		size = roblox.Vector3.new(8, 2, 4),
		right = roblox.Vector3.new(0, 1, 0),
		up = roblox.Vector3.new(-1, 0, 0),
	},
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local FixtureParts: any = loaded.require(server.Functions.FixtureParts)
	local folder: any = roblox.Instance.new("Folder")

	local pieces: { any } = {}
	for _, built: Built in BUILT do
		table.insert(pieces, built.piece)
	end

	FixtureParts(pieces, folder)

	if #folder:GetChildren() ~= #BUILT then
		return false, `The folder held {#folder:GetChildren()} parts, not {#BUILT}`
	end

	for _, built: Built in BUILT do
		local name: string = built.piece.name
		local part: any = folder:FindFirstChild(name)
		if not part or part.ClassName ~= "Part" or part.Parent ~= folder then
			return false, `The folder held no Part named {name}`
		end

		local cframe: any = part.CFrame
		local placed: boolean = (cframe.Position - built.at).Magnitude < CLOSE
			and (cframe.RightVector - built.right).Magnitude < CLOSE
			and (cframe.UpVector - built.up).Magnitude < CLOSE

		if part.Anchored ~= true or part.CanCollide ~= true or part.CanQuery ~= true or part.CanTouch ~= false then
			local flags: string = `anchored {part.Anchored}, collided {part.CanCollide}, queried {part.CanQuery}`

			return false, `{name} was {flags} and touched {part.CanTouch}, not true, true, true and false`
		elseif (part.Size - built.size).Magnitude > CLOSE or not placed then
			return false, `{name} stood {part.Size} at {cframe}, not {built.size} at {built.at} with X {built.right}`
		end
	end

	return true, nil
end
