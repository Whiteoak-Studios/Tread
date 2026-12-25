--[[
    The ghosts' shared state, each a field the Ghost files read and write:
    the rigs drawn, each slot's newest answer and its ghost, the pose the ask
    and each frame reuse, and the ask the server holds
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

local State = require(Packages.Tread.Step.State)

type Slot = Tread.Slot

-- What the newest message that named a slot said of it
export type Answer = {
	feet: vector, -- The server's, in world space
	velocity: vector, -- Studs a second, as the tick left it
	stamp: number, -- The server's clock at the start of the frame that ran the tick
	heard: number, -- The server's clock, as this client reads it, when the message came
	message: number, -- Which message it came in, counted from the switch going on
}

-- What draws one ghost: an invisible part at its box's center, turned by the drawn facing, and the box on it
export type Visual = {
	anchor: Part,
	box: BoxHandleAdornment,
}

local Store = {
	asked = {} :: { number }, -- The slots the server holds as this viewer's ask, nearest first, empty for none
	checkedAt = -math.huge, -- When the drawn players were last looked over for an ask
	messages = 0, -- Messages heard since the switch went on
	rigged = {} :: { [number]: Slot }, -- Each slot the client draws a rig for, by its id
	answers = {} :: { [number]: Answer }, -- By slot
	visuals = {} :: { [number]: Visual }, -- By slot
	pose = State.new(), -- What the ask and each frame reuse
}

return Store
