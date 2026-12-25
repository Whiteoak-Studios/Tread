--[[
    Slide and its Sprinting load in the dev harness: the scenario runs
    through Testbed.run and plans its flat bot as it always has, and
    Sprinting lands a bot and drives it to the sprint, or stops on a failure
--]]

--!strict
local roblox: any = require("@lune/roblox") -- Its typedefs leave out the datatypes

local DevServer = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local SLIDE: string = "dev/Server/Scenarios/Slide.luau"
local TESTBED: string = "dev/Server/Scenarios/Staff/Testbed/init.luau"
local RATES: { simulation: number, relay: number } = { simulation = 60, relay = 20 }
local SPRINT: number = 20 -- The shared table's sprint, in studs/s
local AHEAD: number = 0 -- The flat bot's yaw, along -Z
local SEED: number = 1 -- What every staff bot is built with
local STOP: string = "the case stops at the first bot"
local NO_SLIDE: string = "the dev game's shared table gives no crouch slide"
local LAND: string = "the Slide bot to land"
local REACH: string = "the bot to reach the sprint"

-- One wait asked of the testbed: what it waits for, and a condition's check and seconds where it has them
type Wait = { what: string, done: ((tick: number) -> boolean)?, seconds: number? }

-- A testbed whose waits are recorded, each held unless it is the one named to fail
local function testbedFor(waits: { Wait }, failing: string?): any
	local function settle(what: string): any
		return {
			await = function (_: any): (boolean, string?)
				if what == failing then
					return false, `waited for {what}`
				end

				return true, nil
			end,
		}
	end

	return {
		waitFor = function (_: any, what: string, done: (tick: number) -> boolean, seconds: number): any
			table.insert(waits, { what = what, done = done, seconds = seconds })

			return settle(what)
		end,

		ticks = function (_: any, count: number): any
			local what: string = `{count} ticks`
			table.insert(waits, { what = what, done = nil, seconds = nil })

			return settle(what)
		end,
	}
end

-- A bot's inputs at rest
local function rested(): { [string]: any }
	return { forward = 0, right = 0, yaw = AHEAD, sprint = false, crouch = false, jump = false }
end

return function (): (boolean, string | nil)
	local loaded: DevServer.Loaded = DevServer.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local scenarios: any = server.Scenarios
	local config: any = loaded.require(server.Config.Slide)
	local lift: number = loaded.require(server.Config.Staff).floor.lift
	local shared: { [string]: any } = { rates = RATES, step = { sprint = SPRINT } }
	local printed: { string } = {}
	local plans: { any } = {}

	-- The dev game, its handle holding no target, and a fleet that takes a bot's plan and then stops the run
	local handle: { [string]: any } = {
		getAll = function (): { any }
			return {}
		end,
	}

	local stands: { [any]: any } = {
		[server.Game] = {
			get = function (): (any, any, any)
				return handle, shared, {}
			end,
		},

		[server.Bots.Fleet] = {
			start = function () end,

			entries = function (): { any }
				return {}
			end,

			add = function (plan: any): any
				table.insert(plans, plan)
				error(STOP, 0)
			end,

			clear = function (): { string }
				return {}
			end,
		},
	}

	local globals: { [string]: any } = {
		print = function (line: string)
			table.insert(printed, line)
		end,
	}

	local files: { [any]: string } = { [scenarios.Slide] = SLIDE, [scenarios.Staff.Testbed] = TESTBED }
	local Slide: any = Kit.loader(dataModel, files, stands, loaded.require, globals)(scenarios.Slide)
	if type(Slide) ~= "function" then
		return false, `Slide gave a {type(Slide)}, not the function the Runner calls`
	end

	local testContent: any = roblox.Instance.new("Folder")
	testContent.Name = "TestContent"
	testContent.Parent = dataModel:GetService("Workspace")

	-- 1) With no crouch slide in the shared table the checks stop at once, and it prints its name with no figure
	local plain: boolean, plainReport: string? = Slide()
	if plain or plainReport ~= NO_SLIDE or #printed ~= 1 or printed[1] ~= "Slide: " or #plans > 0 then
		return false, `With no crouch slide Slide gave {plain}, {plainReport}, printed {printed[#printed]}`
	end

	-- 2) With one, its flat bot is planned as it always was, and the fleet's stop fails the run
	shared.step.slide = {}

	local stopped: boolean, stopReport: string? = Slide()
	if stopped or stopReport ~= `the checks threw: {STOP}` or #printed ~= 2 or printed[2] ~= "Slide: " then
		return false, `With the fleet stopping its first bot Slide gave {stopped}, {stopReport}`
	elseif #plans ~= 1 or testContent:FindFirstChild("Slide") then
		return false, `Slide planned {#plans} bots, or left its folder behind`
	end

	local plan: any = plans[1]
	local at: any = roblox.CFrame.new(config.center + config.flat + roblox.Vector3.new(0, lift, 0))
		* roblox.CFrame.Angles(0, AHEAD, 0)

	if
		plan.name ~= "SlideFlat"
		or plan.group ~= "Slide"
		or plan.at ~= at
		or plan.faults ~= nil
		or plan.seed ~= SEED
	then
		return false, `The flat bot was planned as {plan.name} in {plan.group} at {plan.at}, seed {plan.seed}`
	end

	-- Its program writes the flat bot's inputs at rest over whatever the command held, right among them
	local command: { [string]: any } = { forward = 1, right = 1, yaw = 1, sprint = true, crouch = true, jump = true }
	plan.steer(command, 0, vector.zero)

	for name: string, value: any in rested() do
		if command[name] ~= value then
			return false, `The flat bot's program sent {name} {command[name]}, not {value}`
		end
	end

	-- 3) Sprinting lands the bot, waits out the jump cooldown, then drives it until it runs at the sprint
	local Sprinting: any = loaded.require(scenarios.Staff.Sprinting)
	local state: { [string]: any } = { grounded = true, velocity = roblox.Vector3.new(12, 0, -16) }
	local body: any = {
		getState = function (_: any): any
			return state
		end,
	}

	local waits: { Wait } = {}
	local inputs: { [string]: any } = rested()
	local problems: { string } = {}
	local ready: string = `{config.ready} ticks`

	local sprinted: boolean = Sprinting(testbedFor(waits, nil), shared, body, inputs, problems)
	if not sprinted or #problems > 0 or inputs.forward ~= 1 or not inputs.sprint or inputs.crouch then
		return false, `Sprinting gave {sprinted} with {#problems} problems, forward {inputs.forward}`
	elseif #waits ~= 3 or waits[1].what ~= LAND or waits[1].seconds ~= config.waits.settle then
		return false, `Sprinting asked {#waits} waits, the first for {waits[1] and waits[1].what}`
	elseif waits[2].what ~= ready or waits[3].what ~= REACH or waits[3].seconds ~= config.waits.sprint then
		return false, `Sprinting waited for {waits[2].what}, then {waits[3].what}`
	end

	-- The landing holds on a grounded body, and the sprint on a speed across the ground of the sprint less the close
	local landed: (tick: number) -> boolean = waits[1].done :: any
	local reached: (tick: number) -> boolean = waits[3].done :: any
	local grounded: boolean = landed(0)
	local fast: boolean = reached(0) -- 20 studs/s across the ground

	state.grounded = false
	state.velocity = roblox.Vector3.new(0, 30, -15) -- 15 studs/s across the ground, rising fast
	local rising: boolean = reached(0)

	state.velocity = roblox.Vector3.new(12, 0, -15) -- About 19.2 studs/s across the ground
	local short: boolean = reached(0)

	if not grounded or landed(0) or not fast or rising or short then
		return false, `Landed read {grounded}, sprinted read {fast}, {rising} rising and {short} just short`
	end

	-- 4) A wait that fails stops it there with the failure as its one problem, and the bot is never driven
	for _, failing: string in { LAND, ready } do
		local asked: { Wait } = {}
		local untouched: { [string]: any } = rested()
		local found: { string } = {}

		local went: boolean = Sprinting(testbedFor(asked, failing), shared, body, untouched, found)
		if went or #found ~= 1 or found[1] ~= `waited for {failing}` or untouched.forward ~= 0 or untouched.sprint then
			return false, `With {failing} failing Sprinting gave {went}, {found[1]}, forward {untouched.forward}`
		elseif asked[#asked].what ~= failing then
			return false, `With {failing} failing Sprinting still waited for {asked[#asked].what}`
		end
	end

	return true, nil
end
