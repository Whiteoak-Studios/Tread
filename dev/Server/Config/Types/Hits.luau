--[[
    G7's hit agreement types: a shooter's report, a case of the run and a
    pairing's tally, and the functions each of its files defines, one part
    per file, with the table the module returns, their join
--]]

--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Packages = ReplicatedStorage.Packages

local Volt = require(Packages.Volt)

local Shots = require(ServerScriptService.Server.Fixtures.Shots)

export type Key = Player | Volt.Bot

-- One report a shooter's view sent: its counter unwrapped against the reports before it, and the slot it struck
export type Report = {
	counter: number,
	target: number?, -- nil for a miss
}

-- One case of the run: the weapon fired, its targets and how they move, and how long it fires
export type Case = {
	name: string,
	weapon: number, -- The hotbar slot shoot names
	sprint: boolean, -- Whether the targets roam their band at a sprint, or stand idle
	count: number,
	near: number, -- Studs ahead of the spot the targets' band begins
	far: number, -- And ends
	seconds: number,
}

-- What pairing one shooter's reports with the fixture's results found
export type Tally = {
	paired: number,
	lost: number, -- Reports with no result, whose command the server never ran
	unpaired: number, -- Results with no report
	either: number, -- Paired shots either side saw hit a body
	agree: number, -- Paired shots both sides saw hit the same body, whatever the zone
	clientOnly: number, -- The shooter's view hit and the server missed
	serverOnly: number, -- The server hit and the shooter's view missed
	otherBody: number, -- Both hit, different bodies
	clientHits: number, -- Paired shots the shooter's view saw hit
	misses: { [string]: number }, -- Every result the server missed, by its reason
	outside: number, -- Results whose claim lay outside the band
	eitherRate: number?, -- agree over either, nil with none
	pairedRate: number?, -- agree over paired
	clientRate: number?, -- agree over clientHits
}

export type Own = {
	unwrap: (newest: number, wire: number) -> number,
	start: () -> (),
	reports: (key: Key) -> { Report },
	clear: () -> (),
	run: (cases: { Case }) -> (boolean, string),
}

export type Pairing = {
	pair: (reports: { Report }, results: { Shots.Result }) -> Tally,
	line: (name: string, tally: Tally, pings: { number }) -> string,
}

export type Hits = {
	unwrap: index<Own, "unwrap">,
	start: index<Own, "start">,
	reports: index<Own, "reports">,
	clear: index<Own, "clear">,
	run: index<Own, "run">,
	pair: index<Pairing, "pair">,
	line: index<Pairing, "line">,
}

return {}
