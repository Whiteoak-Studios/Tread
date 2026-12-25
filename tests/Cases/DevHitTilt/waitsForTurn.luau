--[[
    HitTilt's DevRig check waits for the head to turn: one that turns on the
    second Heartbeat passes, one that never turns fails naming the wait, and
    one that turns to the wrong place fails on its distance
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local WAIST_TURN: string = "dev/Server/Scenarios/Staff/WaistTurn.luau"
local WAIT_FOR: string = "dev/Server/Functions/WaitFor.luau"
local FRAME: number = 0.25 -- Seconds a stand-in Heartbeat moves the clock on, exact in binary
local MOST_BEATS: number = 100 -- Heartbeats one check may wait before the stand-in stops a wait with no deadline
local LATE: number = 2 -- The Heartbeat after the Waist's turn on which a late head shows it
local LEAN: number = 10 -- Degrees the check is handed
local BEND: number = 40 -- Degrees the shapes bend at most, under the pitch the check turns the Waist by
local WAIST: number = 2.4 -- Studs the shapes tilt about, above the feet
local BOX: any = roblox.Vector3.new(4, 6, 2) -- The stand-in rig's bounds, its root at their middle
local PIVOT: any = roblox.Vector3.new(0, WAIST - BOX.Y / 2, 0) -- Its Waist from its root, at the shapes' own waist
local HEAD: any = roblox.Vector3.new(0, 2.1, 0) -- Its head from its Waist
local PIVOT_FIGURE: string = "the DevRig's Waist pivot stands 2.400 studs above its lowest point, the table's 2.400"
local GAP_FIGURE: string = "its turned head sat 0.000 studs from Shapes.place's"
local MISPLACED: string = "^the DevRig's turned head sat [%d%.]+ studs from Shapes%.place's, past [%d%.]+$"

-- What one check found, and the Heartbeats it waited after turning the Waist
type Result = { problems: { string }, figures: { string }, beats: number }

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local packages: any = dataModel:GetService("ReplicatedStorage").Packages
	local seconds: number = loaded.require(server.Config.HitTilt).waits.turn

	local now: number = 0
	local beats: number = 0
	local shows: number? = nil -- The Heartbeat after the turn on which the head shows it, nil for never
	local astray: boolean = false -- Whether the head turns the other way

	-- The stand-in rig, its clone itself, whose head only a Heartbeat turns
	local root: { [string]: any } = {}
	local head: { [string]: any } = {}
	local attachment: { [string]: any } = {}
	local joint: { [string]: any } = { Attachment0 = attachment }
	local model: { [string]: any } = { PrimaryPart = root }

	local function isA(): boolean
		return true
	end

	-- Stands the head where a turn of the Waist puts it
	local function pose(turn: any)
		head.Position = (root.CFrame * roblox.CFrame.new(PIVOT) * turn):PointToWorldSpace(HEAD)
	end

	head.IsA = isA
	joint.IsA = isA
	model.IsA = isA

	function model.Clone(_: any): any
		return model
	end

	function model.GetDescendants(_: any): { any }
		return {}
	end

	function model.FindFirstChild(_: any, name: string): any
		return name == "Head" and head or joint
	end

	function model.PivotTo(_: any, at: any)
		root.CFrame = at
		attachment.WorldPosition = at:PointToWorldSpace(PIVOT)
		pose(roblox.CFrame.identity)
	end

	function model.GetBoundingBox(_: any): (any, any)
		return root.CFrame, BOX
	end

	-- A Heartbeat: the clock moves, and the head turns on the one it shows on
	local function beat()
		now += FRAME

		local turn: any = joint.Transform
		if not turn then
			return
		end

		beats += 1
		assert(beats <= MOST_BEATS, `the check still waited after {MOST_BEATS} Heartbeats`)

		if beats == shows then
			pose(astray and turn:Inverse() or turn)
		end
	end

	local services: { [string]: any } = {
		RunService = { Heartbeat = { Wait = beat } },

		ReplicatedStorage = {
			Packages = packages,

			FindFirstChild = function (): any
				return model
			end,
		},
	}

	local globals: { [string]: any } = {
		os = {
			clock = function (): number
				return now
			end,
		},

		game = {
			GetService = function (_: any, name: string): any
				return services[name] or dataModel:GetService(name)
			end,
		},
	}

	local files: { [any]: string } = {
		[server.Scenarios.Staff.WaistTurn] = WAIST_TURN,
		[server.Functions.WaitFor] = WAIT_FOR,
	}

	local load: (target: any) -> any = Kit.loader(dataModel, files, {}, loaded.require, globals)
	local WaistTurn: any = load(server.Scenarios.Staff.WaistTurn)

	local testbed: { [string]: any } = {
		own = function () end,

		heartbeat = function (): any
			return {
				await = function (): boolean
					beat()

					return true
				end,
			}
		end,
	}

	-- One check of a rig whose head shows the turn on the Heartbeat given, there or astray
	local function check(showsOn: number?, wrong: boolean): Result
		beats, shows, astray, joint.Transform = 0, showsOn, wrong, nil

		local problems: { string } = {}
		local figures: { string } = {}
		WaistTurn(testbed, { hitShapes = { bend = BEND, Stand = { waist = WAIST } } }, LEAN, problems, figures)

		return { problems = problems, figures = figures, beats = beats }
	end

	-- 1) A head that turns on the second Heartbeat is read there, where Shapes.place puts it
	local late: Result = check(LATE, false)
	local found: string = table.concat(late.problems, "; ")
	local figures: string = table.concat(late.figures, "; ")
	if #late.problems > 0 or figures ~= `{PIVOT_FIGURE}; {GAP_FIGURE}` or late.beats ~= LATE then
		return false, `A head turned on Heartbeat {LATE} gave {found} with {figures} after {late.beats} Heartbeats`
	end

	-- 2) A head that never turns fails naming the wait, once its seconds have passed
	local never: Result = check(nil, false)
	found = table.concat(never.problems, "; ")
	if found ~= `waited {seconds} s for the DevRig's head to turn with its Waist` or #never.figures > 0 then
		return false, `A head that never turned gave {found} with {#never.figures} figures`
	elseif never.beats ~= seconds / FRAME then
		return false, `A head that never turned was waited for over {never.beats} Heartbeats, not {seconds} s of them`
	end

	-- 3) A head turned the other way fails on how far it sits from where Shapes.place puts it
	local wrong: Result = check(LATE, true)
	found = table.concat(wrong.problems, "; ")
	if #wrong.problems ~= 1 or not string.match(found, MISPLACED) then
		return false, `A head turned the wrong way gave {found}`
	end

	return true, nil
end
