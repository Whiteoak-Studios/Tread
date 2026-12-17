--[[
    The taps' shared state: the setup start was handed, the viewers whose
    blocks or withheld records a sink observes, and the command and change
    callbacks, each a field the Taps files read and write here
--]]

--!strict
--!native
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local State = require(script.Parent.Parent.Parent.Step.State)
local Tap = require(script.Parent.Parent.Parent.Codec.Tap)
local TapTypes = require(script.Parent.Parent.Config.Types.Taps)
local Types = require(script.Parent.Parent.Parent.Types)

type Changed = TapTypes.Changed
type Command = State.Command
type Key = TapTypes.Key
type Limits = Command.Limits
type Reason = Tap.Reason
type Sink = Types.Sink
type Stepped = TapTypes.Stepped

export type Listener<T> = { callback: T, connected: boolean }

export type Setup = {
	hash: number, -- The declarations' hash, which a snapshot carries
	reason: (key: Key, slot: number) -> Reason,
	wearing: (slot: number) -> (buffer, buffer),
}

-- One viewer the sinks of one tap observe, and the frame this relay run fills for them
export type Observer = {
	sinks: { Listener<Sink> }, -- Replaced whole on a connect or a disconnect, so a tick's walk keeps it
	body: buffer, -- The blocks so far, each behind its length with its reasons after it
	filled: number,
	blocks: number,
	owner: buffer?, -- The OwnerState handed this run, kept in a buffer made at the first
	ownerLength: number, -- 0 while none was handed this run
	ownerId: number, -- The slot and generation of the character it is for
	lag: number, -- Its view lag in milliseconds
	limits: Limits?, -- The game's lean and cone limits the looks step to, handed with the OwnerState
	looks: { Command }, -- The looks the viewer stepped since the last frame, newest first and the first count current
	count: number,
}

local Store = {
	running = nil :: Setup?, -- The setup, once Taps.start has run
	observers = {} :: { [Key]: Observer }, -- Each viewer whose blocks a sink observes
	withholders = {} :: { [Key]: Observer }, -- Each viewer whose withheld records a sink observes
	commandListeners = {} :: { Listener<Stepped> }, -- Each replaced whole, as an observer's sinks are
	reliableListeners = {} :: { Listener<Changed> },
}

--[[
    The taps' setup, erroring from the caller of the member named before
    Taps.start has run
--]]

function Store.setup(member: string): Setup
	local setup: Setup? = Store.running
	if not setup then
		error(`{member} ran before the server started`, 3)
	end

	return setup
end

return Store
