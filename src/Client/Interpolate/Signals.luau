--[[
    The interpolation's signals, its reveals, hides, looks, held items and
    footsteps, each callback heard until the closure its connect returns
--]]

--!strict
--!native
local Store = require(script.Parent.Store)
local Types = require(script.Parent.Parent.Config.Types.Interpolate)

type DressCallback = Types.DressCallback
type FootstepCallback = Types.FootstepCallback
type HideCallback = Types.HideCallback
type HoldCallback = Types.HoldCallback
type RevealCallback = Types.RevealCallback

local RevealListeners: { [{ nil }]: RevealCallback } = Store.revealListeners
local HideListeners: { [{ nil }]: HideCallback } = Store.hideListeners
local DressListeners: { [{ nil }]: DressCallback } = Store.dressListeners
local HoldListeners: { [{ nil }]: HoldCallback } = Store.holdListeners
local FootstepListeners: { [{ nil }]: FootstepCallback } = Store.footstepListeners

local Signals = {}

--[[
    The member named's refusal of a callback that isn't a function, built
    only then, or nil. The member raises it at level 2 itself, which names
    the line that called it
--]]

local function refusalOf(callback: unknown, member: string): string?
	if type(callback) ~= "function" then
		return `Interpolate.{member} takes a function, not a {typeof(callback)}`
	end

	return nil
end

-- Adds a callback its member has checked to a signal's listeners
local function connect<T>(listeners: { [{ nil }]: T }, callback: T): () -> ()
	local token: { nil } = {}
	listeners[token] = callback

	return function ()
		listeners[token] = nil
	end
end

--[[
    Calls back on each stretch a remote slot starts being sent, and on each
    change of its kind, with the slot table's player for a live player's,
    its look and its held item, nil for nothing. Returns the closure that
    disconnects the callback
--]]

function Signals.onReveal(callback: RevealCallback): () -> ()
	local refusal: string? = refusalOf(callback, "onReveal")
	if refusal then
		error(refusal, 2)
	end

	return connect(RevealListeners, callback)
end

--[[
    Calls back when a slot's stretch ends: once the render time passes its
    hide, or at once when the slot table frees the slot or gives it a new
    life. frozen is true when the stretch was a player's and the newest
    copy of its hide says anti-ESP made it, so its body stays where it
    stood, and the callback comes again with false when that body ends with
    no reveal: on a later copy anti-ESP didn't make, its slot freed or given
    a new life, a spectate's start or end, or its death. Returns the closure
    that disconnects the callback
--]]

function Signals.onHide(callback: HideCallback): () -> ()
	local refusal: string? = refusalOf(callback, "onHide")
	if refusal then
		error(refusal, 2)
	end

	return connect(HideListeners, callback)
end

--[[
    Calls back on each change of a slot's look, the viewer's own slot's
    included, with its values, a table each slot keeps and refills.
    Returns the closure that disconnects the callback
--]]

function Signals.onDress(callback: DressCallback): () -> ()
	local refusal: string? = refusalOf(callback, "onDress")
	if refusal then
		error(refusal, 2)
	end

	return connect(DressListeners, callback)
end

--[[
    Calls back on each change of a slot's held item, nil for nothing held,
    the viewer's own slot's included. Returns the closure that disconnects
    the callback
--]]

function Signals.onHold(callback: HoldCallback): () -> ()
	local refusal: string? = refusalOf(callback, "onHold")
	if refusal then
		error(refusal, 2)
	end

	return connect(HoldListeners, callback)
end

--[[
    Calls back on each footstep entry a block carries, a culled enemy's
    step, in one table each call refills, so a callback copies what it
    keeps. Returns the closure that disconnects the callback
--]]

function Signals.onFootstep(callback: FootstepCallback): () -> ()
	local refusal: string? = refusalOf(callback, "onFootstep")
	if refusal then
		error(refusal, 2)
	end

	return connect(FootstepListeners, callback)
end

return Signals
