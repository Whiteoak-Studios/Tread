--[[
    WaitFor asks done before its deadline and its deadline before each
    Heartbeat, giving true once done says so and false once its seconds have
    passed, on a stand-in clock that only a Heartbeat moves on
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local MODULE: string = "dev/Server/Functions/WaitFor.luau"
local FRAME: number = 0.25 -- Seconds a stand-in Heartbeat moves the clock on, exact in binary
local SECONDS: number = 1 -- The longer waits' deadline, four frames on
local DONE_AFTER: number = 2 -- Heartbeats before the passing wait's done says so

-- One wait: its seconds, the Heartbeats before done says so (nil for never), and what it must give
type Trial = { name: string, seconds: number, after: number?, gives: boolean, beats: number }

-- Each answer worked from the rule: done is asked, then the deadline, then a Heartbeat waited, until one ends it
local TRIALS: { Trial } = {
	{ name = "done at once with no time", seconds = 0, after = 0, gives = true, beats = 0 },
	{ name = "never done with no time", seconds = 0, after = nil, gives = false, beats = 0 },
	{ name = "done after two frames", seconds = SECONDS, after = DONE_AFTER, gives = true, beats = DONE_AFTER },
	{ name = "never done in a second", seconds = SECONDS, after = nil, gives = false, beats = SECONDS / FRAME },
}

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local server: any = loaded.game:GetService("ServerScriptService").Server
	local now: number = 0
	local beats: number = 0

	-- A clock that stands still between Heartbeats, and a game whose RunService's Heartbeat moves it a frame on
	local clock: { [string]: any } = {
		clock = function (): number
			return now
		end,
	}

	local runService: { [string]: any } = {
		Heartbeat = {
			Wait = function (_: any)
				now += FRAME
				beats += 1
			end,
		},
	}

	local place: { [string]: any } = {
		GetService = function (_: any, name: string): any
			assert(name == "RunService", `WaitFor asked the game for {name}`)

			return runService
		end,
	}

	local globals: { [string]: any } = { os = clock, game = place }
	local load: (target: any) -> any = Kit.loader(
		loaded.game,
		{ [server.Functions.WaitFor] = MODULE },
		{},
		loaded.require,
		globals
	)
	local WaitFor: any = load(server.Functions.WaitFor)

	for _, trial: Trial in TRIALS do
		now, beats = 0, 0
		local asked: number = 0

		local gave: boolean = WaitFor(trial.seconds, function (): boolean
			asked += 1

			return trial.after ~= nil and beats >= trial.after
		end)

		if gave ~= trial.gives or beats ~= trial.beats then
			return false,
				`{trial.name}: WaitFor gave {gave} after {beats} Heartbeats, not {trial.gives} after {trial.beats}`
		elseif asked ~= beats + 1 then
			return false, `{trial.name}: done was asked {asked} times over {beats} Heartbeats, not once more than them`
		end
	end

	return true, nil
end
