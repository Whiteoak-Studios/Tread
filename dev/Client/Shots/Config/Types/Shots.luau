--[[
    The shooter's types: one posture's placed shapes crossed to Vector3, and
    the functions each of its files defines, one part per file, with the
    table the module returns, their join
--]]

--!strict
--!native
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packages = ReplicatedStorage.Packages

local Tread = require(Packages.Tread)

-- One posture's placed shapes crossed to Vector3, which the capsule test reads
export type Crossed = {
	body: Tread.Shape,
	zones: { [string]: Tread.Shape },
}

export type Own = {
	start: (client: Tread.Client, shared: Tread.Shared) -> (),
	sample: (command: Tread.Command) -> (),
}

export type Targets = {
	strike: (from: Vector3, to: Vector3, posedAt: number, due: number) -> number?,
}

export type Shots = {
	start: index<Own, "start">,
	sample: index<Own, "sample">,
	strike: index<Targets, "strike">,
}

return {}
