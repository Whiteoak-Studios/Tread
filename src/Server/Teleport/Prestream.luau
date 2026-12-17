--[[
    A player's teleport destination made ready on a thread of its own: the
    game's prestream hook, whose Promise settles it, or the engine's stream
--]]

--!strict
local Config = require(script.Parent.Parent.Parent.Config)

type ServerSettings = Config.ServerSettings

-- What Tread calls on the Promise a game's prestream hook returns, and the hook itself
type Pending = { andThen: (self: Pending, ready: () -> (), rejected: (reason: unknown) -> ()) -> unknown }
type Hook = (player: Player, at: CFrame) -> Pending

local Failure: string = "" -- What a prestream hook or a stream last threw, with its stack

local Prestream = {}

-- Keeps where a hook's or a stream's error was raised, with its stack, for the warning that follows it
local function keepFailure(message: unknown)
	Failure = debug.traceback(tostring(message), 2)
end

-- Streams the area around a point in for a player, giving up after timeout seconds
local function stream(player: Player, position: Vector3, timeout: number)
	player:RequestStreamAroundAsync(position, timeout)
end

-- Hands the game's prestream hook the destination, and hangs both ways its Promise can settle on it
local function chain(hook: Hook, player: Player, at: CFrame, ready: () -> (), rejected: (reason: unknown) -> ())
	hook(player, at):andThen(ready, rejected)
end

--[[
    A player's destination made ready: the game's prestream hook, whose
    Promise settles it, or with none the engine's stream around it, which
    gives up after the teleport timeout. A hook that throws, a Promise that
    rejects and a stream that fails are each warned, and the destination
    counts as ready. Each way ends in settle, the init's own count of it
--]]

function Prestream.prepare(
	server: ServerSettings,
	player: Player,
	at: CFrame,
	settle: (slot: number, serial: number) -> (),
	slot: number,
	serial: number
)
	local hook: Hook? = server.prestream
	if hook == nil then
		local timeout: number = server.teleport.timeout
		if not xpcall(stream, keepFailure, player, at.Position, timeout) then
			warn(`Streaming in {player.Name}'s teleport destination failed, so it counts as ready: {Failure}`)
		end

		settle(slot, serial)

		return
	end

	local function ready()
		settle(slot, serial)
	end

	local function rejected(reason: unknown)
		local because: string = tostring(reason)
		warn(`The prestream hook's Promise rejected for {player.Name}'s teleport, so it counts as ready: {because}`)
		settle(slot, serial)
	end

	if not xpcall(chain, keepFailure, hook, player, at, ready, rejected) then
		local name: string = player.Name
		warn(`The prestream hook threw or gave no Promise for {name}'s teleport, so it counts as ready: {Failure}`)
		settle(slot, serial)
	end
end

return Prestream
