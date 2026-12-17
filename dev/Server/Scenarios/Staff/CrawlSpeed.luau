--[[
    The dev rules' crawl speed: what the shared table's rules function caps
    a downed body's step at on the ground while nobody revives it, read from
    the function itself with the declarations' starts in its blocks
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local Command = require(Packages.Tread.Codec.Command)

-- A declared field's value when a body is built, as the step's own blocks start it: its start, else false or 0
local function startOf(field: Tread.Field): any
	if field.start ~= nil then
		return field.start
	elseif field.type == "bool" then
		return false
	end

	return 0
end

return function (shared: Tread.Shared): number
	local command: Tread.Command = Command.new()
	local block: { [string]: any } = {}
	local fields: { [string]: any } = {}

	for _, field: Tread.Field in shared.fields.rules do
		block[field.name] = startOf(field)
	end

	for _, field: Tread.Field in shared.fields.server do
		fields[field.name] = startOf(field)
	end

	local step: Tread.RuleStep = {
		command = command,
		pressed = command.pressed,
		grounded = true,
		mode = "Ground",
		posture = "Downed",
		airTicks = 0,
		groundTicks = 0,
		fields = fields,
		held = {},
		block = block,
		isNpc = false,
	}

	local allow: Tread.Allow = { jump = true, sprint = true, crouch = true, stand = true, slide = false }

	return shared.rules(step, allow)
end
