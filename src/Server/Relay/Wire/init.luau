--[[
    The relay's layouts across an Actor's boundary: the hand-in every worker
    shares, each worker's own, its result with the copy of each view it ran
    and its clocks' order, every writer the exact inverse of its reader
--]]

--!strict
--!native
local Collect = require(script.Collect)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Copies = require(script.Copies)
local HandIn = require(script.HandIn)
local Merge = require(script.Parent.Parent.Parent.Functions.Merge)
local Result = require(script.Result)
local Turn = require(script.Parent.Turn)
local Types = require(script.Parent.Config.Types.Wire)
local Unpack = require(script.Unpack)

local SLOTS: number = Constants.SLOTS
local BITS: number = 8 -- A byte's, each one slot's or one walk place's mark in a row
local ROW_BYTES: number = SLOTS // BITS -- A viewer's row of anti-ESP's answers, a bit a slot, as AntiEsp.answers lays it

-- The calls a front queues for a worker's views between runs, each taking a slot, a value or both
local SHOT_NEAR: number = 1 -- slot, and the relay tick through which the raised rate lasts
local REVEAL: number = 2 -- slot
local REVEAL_ALL: number = 3 -- the run its records' floor starts at
local SET_DISTANCE: number = 4 -- the render distance
local REMOVE: number = 5
local REJECT: number = 6 -- The unwrapped run whose result the front refused

-- The events of a turn, in the order its ports were called
local SEND: number = 1
local RELAYED: number = 2 -- A tap on the block just sent, its bytes that block's
local HEARD: number = 4
local WITHHELD_SEND: number = 5
local WITHHELD_TAP: number = 6 -- A tap on the withheld block just sent

-- The sections a worker's clocks time with relay.clocks on, an f64 each in this order: its turns' parts summed over
-- them, as Turn.clocks lays them out, then its run's own parts
local CLOCKS: { string } = {
	"head",
	"gather",
	"measure",
	"settle",
	"schedule",
	"place",
	"send",
	"unpack",
	"bodies",
	"grid",
	"ready",
	"turns",
	"views",
	"pack",
}

local CLOCK_AT: { [string]: number } = {} -- Each section's offset in a worker's clocks
for index: number, name: string in CLOCKS do
	CLOCK_AT[name] = (index - 1) * 8
end

type Tuning = Turn.Tuning

-- The types callers name through the wire, which its types file holds
export type Shared = Types.Shared
export type Calls = Types.Calls
export type Hand = Types.Hand
export type Copy = Types.Copy
export type Writer = Types.Writer
export type Reader = Types.Reader

local Wire = {
	ROW_BYTES = ROW_BYTES,
	SHOT_NEAR = SHOT_NEAR,
	REVEAL = REVEAL,
	REVEAL_ALL = REVEAL_ALL,
	SET_DISTANCE = SET_DISTANCE,
	REMOVE = REMOVE,
	REJECT = REJECT,
	SEND = SEND,
	RELAYED = RELAYED,
	HEARD = HEARD,
	WITHHELD = WITHHELD_SEND,
	WITHHELD_TAP = WITHHELD_TAP,
	CLOCKS = CLOCKS,
	CLOCK_AT = CLOCK_AT,
	CLOCK_BYTES = #CLOCKS * 8, -- A worker's clocks' length
}

-- Bands with none in them, for the front to work its own out into or a reader to fill
function Wire.tuning(): Tuning
	return {
		bands = 0,
		flags = 0,
		crowdSize = 0,
		crowdRate = 0,
		crowdFloor = 0,
		aims = {},
		floors = {},
		enters = {},
		leaves = {},
	}
end

-- Every function a part lists is defined with its signature, and every function a file defines is listed
local _: Types.Own, _: Types.HandIn, _: Types.Unpack, _: Types.Result, _: Types.Copies, _: Types.Collect =
	Wire, HandIn, Unpack, Result, Copies, Collect
local _: typeof(Wire), _: typeof(HandIn), _: typeof(Unpack), _: typeof(Result), _: typeof(Copies), _: typeof(Collect) =
	Wire :: Types.Own,
	HandIn :: Types.HandIn,
	Unpack :: Types.Unpack,
	Result :: Types.Result,
	Copies :: Types.Copies,
	Collect :: Types.Collect

-- Each sibling's functions join the module's table, and a name defined twice stops the load
Merge(Wire, { HandIn, Unpack, Result, Copies, Collect }, "Wire")

return Wire :: Types.Wire
