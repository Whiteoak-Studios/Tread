--[[
    A wire command copied whole, the buffer of its game fields as well, for
    the prediction fixtures that keep each command a Move carried
--]]

--!strict
return function (wire: any): any
	-- The Move's sender reuses its wires, so the copy takes a buffer of its own
	local fields: buffer = buffer.create(buffer.len(wire.fields))
	buffer.copy(fields, 0, wire.fields, 0, buffer.len(wire.fields))

	return {
		moveX = wire.moveX,
		moveZ = wire.moveZ,
		buttons = wire.buttons,
		yaw = wire.yaw,
		pitch = wire.pitch,
		lean = wire.lean,
		headYaw = wire.headYaw,
		headPitch = wire.headPitch,
		fields = fields,
		check = wire.check,
	}
end
