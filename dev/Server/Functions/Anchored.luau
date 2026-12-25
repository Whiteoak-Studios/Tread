--[[
    An anchored part that touches nothing, colliding and queried or not,
    named, sized and placed in a parent
--]]

--!strict
return function (
	name: string,
	size: Vector3,
	cframe: CFrame,
	canCollide: boolean,
	canQuery: boolean,
	parent: Instance
): Part
	local made: Part = Instance.new("Part")
	made.Name = name
	made.Anchored = true
	made.CanCollide = canCollide
	made.CanQuery = canQuery
	made.CanTouch = false
	made.Size = size
	made.CFrame = cframe
	made.Parent = parent

	return made
end
