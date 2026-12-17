--[[
    Builds each of the step's fixture parts given into the folder, as an
    anchored Part that collides, is queried and touches nothing
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Anchored = require(ServerScriptService.Server.Functions.Anchored)
local Engine = require(ReplicatedStorage.Packages.Tread.Step.Engine)
local Geometry = require(ServerScriptService.Fixtures.Step.Geometry)

type Piece = Geometry.Part

return function (parts: { Piece }, folder: Folder)
	local canCollide: boolean = true
	local canQuery: boolean = true
	for _, piece: Piece in parts do
		local size: Vector3 = Engine.toVector3(piece.size)
		local cframe: CFrame = CFrame.new(Engine.toVector3(piece.center)) * CFrame.Angles(0, 0, math.rad(piece.tilt))
		Anchored(piece.name, size, cframe, canCollide, canQuery, folder)
	end
end
