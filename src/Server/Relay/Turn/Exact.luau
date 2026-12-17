--[[
    The buffer a block of exactly length bytes goes in, a viewer's own or a
    withheld one, made the first time that length is sent
--]]

--!strict
--!native
-- Whiteoak TODO: Volt sends a buffer field whole, so each block goes in a buffer of its exact length, kept here
-- once per length and reused, at most 889 buffers and Volt's copy of each block, and more for the taps' expanded
-- blocks while a sink observes; a buffer field that takes a length would remove both, a Volt task if G3 shows the cost
local Outgoing: { [number]: buffer } = {}

return function (length: number): buffer
	local kept: buffer? = Outgoing[length]
	if kept then
		return kept
	end

	local made: buffer = buffer.create(length)
	Outgoing[length] = made

	return made
end
