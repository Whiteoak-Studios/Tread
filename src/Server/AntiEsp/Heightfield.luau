--[[
    A game's heightfield contact query. Its own thread separates a
    synchronous answer from a yield, even one that yields a boolean.
    A failed segment gives no answer to the pair
--]]

--!strict
--!native
local Config = require(script.Parent.Parent.Parent.Config)
local Engine = require(script.Parent.Parent.Parent.Step.Engine)
local Store = require(script.Parent.Store)

type TerrainBlocked = Config.TerrainBlocked

local Heightfield = {}

local function finite(value: vector): boolean
	return value - value == vector.zero
end

-- Count every unresolved query but warn only once between stats reads
local function failed(reason: string): nil
	Store.terrainFailures += 1

	if Store.terrainFailures == 1 then
		warn(`Tread server.antiEsp.terrainBlocked: {reason}. The pair is pending under the existing visibility policy`)
	end

	return nil
end

--[[
    Reuse one thread on the serial path. Only this loop can yield the
    completion token. Discard a failed thread, closing it if suspended,
    so a later resume cannot finish an earlier segment
--]]

function Heightfield.new(provider: TerrainBlocked): (vector, vector) -> boolean?
	local completed: {} = {}
	local function run(origin: Vector3, direction: Vector3)
		while true do
			local result: boolean = provider(origin, direction)
			origin, direction = coroutine.yield(completed, result)
		end
	end

	local worker: thread = coroutine.create(run)

	return function (origin: vector, direction: vector): boolean?
		if not finite(origin) or not finite(direction) or not finite(origin + direction) then
			return failed("nonfinite segment")
		end

		Store.terrainCalls += 1
		local ok: boolean, token: unknown, result: unknown =
			coroutine.resume(worker, Engine.toVector3(origin), Engine.toVector3(direction))

		if not ok then
			worker = coroutine.create(run)
			return failed(type(token) == "string" and token or "provider error")
		elseif not rawequal(token, completed) then
			coroutine.close(worker)
			worker = coroutine.create(run)
			return failed("provider yielded")
		elseif type(result) ~= "boolean" then
			return failed("expected a boolean")
		end

		if result then
			Store.terrainHits += 1
		end

		return result
	end
end

return Heightfield
