--[[
    The client handle's callbacks: a signal's callbacks told and connected,
    and the warnings a callback, a rig hook or the owner's frame raises
--]]

--!strict
local Callbacks = {
	-- The warn every warning of the handle goes through, which start sets to one read through the handle's own
	-- environment at each call
	warn = warn :: (message: string) -> (),
}

-- Runs where a game callback's error was raised, so its warning keeps the callback's stack
local function warnCallback(message: unknown)
	Callbacks.warn(
		`A client callback threw, and the other callbacks still ran: {debug.traceback(tostring(message), 2)}`
	)
end

-- Runs where one of the game's rig hooks raised an error, so its warning keeps the hook's stack
function Callbacks.warnHook(message: unknown)
	Callbacks.warn(`A rig hook threw, and the client carried on without it: {debug.traceback(tostring(message), 2)}`)
end

-- Runs where the owner's frame raised an error, a game hook's in it included, so its warning keeps the stack
function Callbacks.warnFrame(message: unknown)
	Callbacks.warn(
		`The owner's prediction threw this frame, and the rest still drew: {debug.traceback(tostring(message), 2)}`
	)
end

--[[
    Tells every callback of a signal, each under its own xpcall, so one
    that throws is warned with its stack and stops neither the others nor
    the caller
--]]

function Callbacks.fire<A...>(listeners: { [{ nil }]: (A...) -> () }, ...: A...)
	-- A copy, so a callback connected mid-fire waits for the next one and one disconnected mid-fire is skipped
	for token: { nil }, callback: (A...) -> () in table.clone(listeners) do
		if listeners[token] then
			xpcall(callback, warnCallback, ...)
		end
	end
end

-- Connects a game callback to a signal, and gives back the closure that disconnects it
function Callbacks.connect<A...>(listeners: { [{ nil }]: (A...) -> () }, callback: (A...) -> (), member: string): () -> ()
	if type(callback) ~= "function" then
		error(`client:{member} takes a function, not a {typeof(callback)}`, 3)
	end

	local token: { nil } = {}
	listeners[token] = callback

	-- Cleanup
	return function ()
		listeners[token] = nil
	end
end

return Callbacks
