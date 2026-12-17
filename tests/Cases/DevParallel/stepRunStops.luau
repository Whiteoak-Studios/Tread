--[[
    ParallelStep's run with a stand-in pool and no test content in the
    place: the throw that stops it before P2 is its stop, the main thread's
    casts are destroyed after it, and every probe after P9 is a problem
--]]

--!strict
local Harness = require("../../Fixtures/DevServer/Harness")
local Kit = require("../../Fixtures/Exploits/Kit")

local STEP: string = "dev/Server/Parallel/Step.luau"
local THROWN: string = "Workspace.TestContent is missing, so P2 has no parts to plan its queries beside"
local LATER: { string } = { "P2 did not run", "P7 did not run", "P3 did not run" }
local SEPARATOR: string = " | "

return function (): (boolean, string | nil)
	local loaded: Harness.Loaded = Harness.load()
	local dataModel: any = loaded.game
	local server: any = dataModel:GetService("ServerScriptService").Server
	local replicated: any = dataModel:GetService("ReplicatedStorage")
	local workers: number = loaded.require(server.Config.Parallel).step.workers
	local destroyed: number = 0

	-- The pool runs the body on no clones and gives a throw as the real one does, and nothing answers
	local pool: { [string]: any } = {
		with = function (_workers: number, body: ({ any }) -> string?, _template: any): string?
			local ran: boolean, result: any = pcall(body, {})
			if not ran then
				return `it threw: {result}`
			end

			return result
		end,

		answering = function (_actors: { any }, _callback: (...any) -> (), work: (events: { any }) -> ())
			work({})
		end,

		within = function (_seconds: number, check: () -> boolean): boolean
			return check()
		end,
	}

	-- The main thread's casts, counted as they are destroyed
	local engine: { [string]: any } = {
		casts = function (_collision: any): any
			return {
				destroy = function ()
					destroyed += 1
				end,
			}
		end,
	}

	-- The dev shared table stands in, since the real one waits for test content Lune's Workspace never holds
	local results: { [any]: any } = {
		[replicated.Shared.Dev.Config] = { collision = {} },
		[replicated.Packages.Tread.Step.Engine] = engine,
		[server.Parallel.Pool] = pool,
	}

	local Step: any =
		Kit.loader(dataModel, { [server.Parallel.Step] = STEP }, results, loaded.require)(server.Parallel.Step)
	local lines: { string }, problems: { string } = Step.run()

	-- 1) The throw before P2 is the run's stop, its first problem
	if problems[1] ~= `stopped short: it threw: {THROWN}` then
		return false, `The run's problems were {table.concat(problems, SEPARATOR)}`
	end

	-- 2) Every probe after P9 is a problem of its own, in order, and only P9 gave lines, a line a clone
	for index: number, problem: string in LATER do
		local at: number = #problems - #LATER + index
		if problems[at] ~= problem then
			return false, `Problem {at} was {problems[at]}, not {problem}`
		end
	end

	if #lines ~= workers then
		return false, `The run gave {#lines} lines, not P9's {workers}`
	end

	-- 3) The main thread's casts were destroyed once, after the throw
	if destroyed ~= 1 then
		return false, `The main thread's casts were destroyed {destroyed} times`
	end

	return true, nil
end
