--[[
    A stand-in for the dev server's parallel pool: numbered clones whose
    messages a case answers, events that fire straight into the pool's
    callback, and waits that pass at once, each template and wait kept
--]]

--!strict

-- One clone: its number from 1, and every message it was sent, the topic first
export type Clone = {
	worker: number,
	sent: { { any } },
	SendMessage: (self: Clone, topic: string, ...any) -> (),
	GetAttribute: (self: Clone, name: string) -> unknown,
}

-- What a case does with a message a clone was sent, answering through the event it carries or not at all
export type Answer = (clone: Clone, topic: string, ...any) -> ()

export type Pool = {
	clones: { Clone }, -- The clones the latest with made
	templates: { any }, -- The template each with was given
	waits: { number }, -- The seconds each within was given
	with: (workers: number, body: ({ any }) -> string?, template: any) -> string?,
	answering: (actors: { any }, callback: (...any) -> (), work: (events: { any }) -> ()) -> (),
	within: (seconds: number, check: () -> boolean) -> boolean,
}

local Pool = {}

--[[
    A pool whose clones hand every message to the answer given, each clone
    reading its attributes from the table given
--]]

function Pool.new(answer: Answer, attributes: { [string]: unknown }): Pool
	local pool: Pool

	local function newClone(worker: number): Clone
		return {
			worker = worker,
			sent = {},

			SendMessage = function (self: Clone, topic: string, ...: any)
				table.insert(self.sent, { topic, ... })
				answer(self, topic, ...)
			end,

			GetAttribute = function (_: Clone, name: string): unknown
				return attributes[name]
			end,
		}
	end

	pool = {
		clones = {},
		templates = {},
		waits = {},

		-- Gives the body's reason or a throw as the real pool does, the clones made fresh each time
		with = function (workers: number, body: ({ any }) -> string?, template: any): string?
			table.insert(pool.templates, template)
			table.clear(pool.clones)

			for worker: number = 1, workers do
				table.insert(pool.clones, newClone(worker))
			end

			local ran: boolean, result: any = pcall(body, pool.clones)
			if not ran then
				return `it threw: {result}`
			end

			return result
		end,

		-- An event a clone, firing into the callback until the work is over, as the real pool disconnects them
		answering = function (actors: { any }, callback: (...any) -> (), work: (events: { any }) -> ())
			local live: boolean = true
			local events: { any } = {}

			for _ in actors do
				table.insert(events, {
					Fire = function (_: any, ...: any)
						if live then
							callback(...)
						end
					end,
				})
			end

			local ran: boolean, thrown: unknown = pcall(work, events)
			live = false

			if not ran then
				error(thrown, 0)
			end
		end,

		within = function (seconds: number, check: () -> boolean): boolean
			table.insert(pool.waits, seconds)

			return check()
		end,
	}

	return pool
end

return Pool
