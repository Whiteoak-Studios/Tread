--[[
    The approved example's declared fields, built fresh on every call:
    Frontier Zero's command, rules, server, slot and held fields
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SHOTS_PER_COMMAND: number = 4 -- Frontier Zero's Ballistics.shotsPerCommand

local State = require(ReplicatedStorage.Packages.Tread.Step.State)

type Fields = State.Fields

return function (): Fields
	return {
		command = {
			{ name = "slot", kind = "held", type = "uint", bits = 3, max = 6 },

			{
				name = "shots",
				kind = "dropped",
				type = "group",
				count = SHOTS_PER_COMMAND,
				fields = {
					{ name = "sequence", type = "uint", bits = 6 },
					{ name = "class", type = "uint", bits = 2 },
					{ name = "renderTick", type = "uint", bits = 16 },
					{ name = "fraction", type = "uint", bits = 8 },
					{ name = "yaw", type = "uint", bits = 16 },
					{ name = "pitch", type = "int", bits = 16 },
				},
			},
		},

		rules = {
			{ name = "sinceJump", type = "uint", bits = 4, start = 0 },
			{ name = "sinceShot", type = "uint", bits = 4, start = 15 },
		},

		server = {
			{ name = "beingRevived", type = "bool", start = false },
		},

		slot = {
			{ name = "head", type = "uint", bits = 16, optional = true },
			{ name = "torso", type = "uint", bits = 16, optional = true },
			{ name = "leg", type = "uint", bits = 16, optional = true },
			{ name = "face", type = "uint", bits = 16, optional = true },
			{ name = "shirt", type = "uint", bits = 16, optional = true },
			{ name = "pants", type = "uint", bits = 16, optional = true },
		},

		held = {
			{ name = "item", type = "uint", bits = 16, optional = true },
			{ name = "skin", type = "uint", bits = 16, optional = true },
		},
	}
end
