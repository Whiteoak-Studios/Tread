--[[
    The Teleport scenario and its two staff helpers load through the dev
    harness: a landing judged, the real player's check with no player or no
    include, and the scenario refused with no test content to lay its floor
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local TELEPORT: string = "dev/Server/Scenarios/Teleport.luau"
local JUDGE_LANDING: string = "dev/Server/Scenarios/Staff/JudgeLanding.luau"
local PLAZA_TELEPORT: string = "dev/Server/Scenarios/Staff/PlazaTeleport.luau"
local TESTBED: string = "dev/Server/Scenarios/Staff/Testbed/init.luau"
local NAME: string = "the case's body"
local YAW: number = 1 -- Radians the destination faces, off zero so a facing check that drops the turn shows
local TURN: number = 2 * math.pi -- A whole turn, which a landed facing may differ by and still match
local WRONG: number = 0.5 -- Radians a bad landing faces off its destination's look
local AT: any = roblox.CFrame.new(10, 20, 30) * roblox.CFrame.Angles(0, YAW, 0)
local OFF: any = roblox.Vector3.new(1, 0, 0) -- Studs a bad landing's feet stand from its destination
local MOVING: any = roblox.Vector3.new(0, 0, 3) -- Studs a second a bad landing still moves at
local RATES: { simulation: number, relay: number } = { simulation = 60, relay = 20 }
local TIMEOUT: number = 3 -- Seconds the stand-in settings give a teleport to land
local SECONDS: number = 5 -- Seconds the scenario would give each teleport
local NO_PLAYER: string = "no real player in the server has a character to teleport along the plaza"
local NO_INCLUDE: string = "the shared table's collision has no include list to find the plaza's ground with"
local NO_CONTENT: string =
	"its floor could not be laid: Workspace.TestContent is missing, so the dev game's casts include nothing this could build in"

-- Each problem a bad landing gives, in the order the judge finds them, the first three only in part
local BAD: { string } = {
	`{NAME} landed 1 studs from its destination`,
	"radians off its destination's look",
	`{NAME} landed moving at`,
	`{NAME}'s epoch went from 3 to 5, not one on`,
	`{NAME} landed with 2 commands still queued`,
	`onTeleported heard {NAME} land 2 times, not once`,
}

-- The character testbed:real gives the real player's check, and the one problem it stops on
type Stop = { real: any, expected: string }

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local scenarios: any = server.Scenarios
	local printed: { string } = {}

	-- The dev game, its handle holding no target and its collision no include, and the fleet holding no bot stand in
	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,
	}

	local stands: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				return handle, { rates = RATES, collision = {} }, { teleport = { timeout = TIMEOUT } }
			end,
		},

		[server.Bots.Fleet] = {
			start = function () end,

			entries = function (): { any }
				return {}
			end,

			clear = function (): { string }
				return {}
			end,
		},
	}

	local files: { [any]: string } = {
		[scenarios.Teleport] = TELEPORT,
		[scenarios.Staff.JudgeLanding] = JUDGE_LANDING,
		[scenarios.Staff.PlazaTeleport] = PLAZA_TELEPORT,
		[scenarios.Staff.Testbed] = TESTBED,
	}

	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local load: (target: any) -> any = Kit.loader(dataModel, files, stands, loaded.require, globals)

	-- 1) A landing that set all it should passes, across the epoch's wrap and a whole turn of facing
	local JudgeLanding: any = load(scenarios.Staff.JudgeLanding)
	local good: { string } = {}
	JudgeLanding(NAME, {
		before = {
			root = AT.Position,
			facing = YAW,
			velocity = roblox.Vector3.zero,
			epoch = 255,
			platform = 0,
			queued = 3,
		},
		at = AT,
		scheduled = 10,
		after = {
			root = AT.Position,
			facing = YAW - TURN,
			velocity = roblox.Vector3.zero,
			epoch = 0,
			platform = 0,
			queued = 0,
		},
		landed = 11,
		heard = 1,
	}, good)

	if #good > 0 then
		return false, `A landing that set all it should gave {table.concat(good, "; ")}`
	end

	-- 2) A landing that never came, and one that got every check wrong, each give what they got wrong
	local missed: { string } = {}
	JudgeLanding(NAME, { before = {}, at = AT, scheduled = 10, after = nil, landed = nil, heard = 0 }, missed)

	if #missed ~= 1 or missed[1] ~= `{NAME} never landed` then
		return false, `A landing that never came gave {table.concat(missed, "; ")}`
	end

	local bad: { string } = {}
	JudgeLanding(NAME, {
		before = {
			root = AT.Position,
			facing = YAW,
			velocity = roblox.Vector3.zero,
			epoch = 3,
			platform = 0,
			queued = 3,
		},
		at = AT,
		scheduled = 10,
		after = {
			root = AT.Position + OFF,
			facing = YAW + WRONG,
			velocity = MOVING,
			epoch = 5,
			platform = 0,
			queued = 2,
		},
		landed = 11,
		heard = 2,
	}, bad)

	if #bad ~= #BAD then
		return false, `A bad landing gave {#bad} problems, not {#BAD}: {table.concat(bad, "; ")}`
	end

	for index: number, expected: string in BAD do
		if not string.find(bad[index], expected, 1, true) then
			return false, `A bad landing's problem {index} was {bad[index]}, not one holding {expected}`
		end
	end

	-- 3) The real player's check stops on no real player, and then on a collision with no include
	local PlazaTeleport: any = load(scenarios.Staff.PlazaTeleport)
	local character: { [string]: any } = {}
	local stops: { Stop } = {
		{ real = nil, expected = NO_PLAYER },
		{ real = character, expected = NO_INCLUDE },
	}

	for _, stop: Stop in stops do
		local testbed: { [string]: any } = {
			real = function (): (any, any)
				return nil, stop.real
			end,
		}

		local problems: { string } = {}
		local figures: { string } = {}
		PlazaTeleport(testbed, problems, figures, SECONDS)

		if #problems ~= 1 or problems[1] ~= stop.expected or #figures > 0 then
			return false, `The real player's check gave {table.concat(problems, "; ")} with {#figures} figures`
		end
	end

	-- 4) The scenario loads with its helpers, and with no test content its floor is refused and nothing prints
	local Teleport: any = load(scenarios.Teleport)
	if type(Teleport) ~= "function" then
		return false, `Teleport gave a {type(Teleport)}, not a function`
	end

	local passed: boolean, report: string? = Teleport()
	if passed or report ~= NO_CONTENT or #printed > 0 then
		return false, `With no test content Teleport gave {passed}, {report}, and printed {#printed} lines`
	end

	return true, nil
end
