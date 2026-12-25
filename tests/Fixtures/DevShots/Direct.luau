--[[
    The nearest zone struck when the dev game tests every zone directly,
    and any disagreement with the same shot taken through the body first
--]]

--!strict

return function (ballistics: any, placed: any, origin: any, unit: any, length: number): (string?, number, string?)
	local nearest: string? = nil
	local distance: number = 0

	for name: string, shape: any in placed.zones do
		local hit: number? = ballistics.enter(origin, unit, length, shape)
		if hit and (not nearest or hit < distance) then
			nearest = name
			distance = hit
		end
	end

	local zone: string?, along: number = ballistics.zone(origin, unit, length, placed.body, placed.zones)
	if zone ~= nearest or along ~= distance then
		return nearest, distance, `direct {nearest} at {distance}, through the body {zone} at {along}`
	end

	return nearest, distance, nil
end
