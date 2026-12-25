--[[
    The interpolation's shared state: what start was given, the render clock
    and the acknowledgment, the slot table, each slot's stretch, place, ring,
    look parts and hold, the signals' callbacks, and the layouts they share
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Codec.Block)
local Command = require(script.Parent.Parent.Parent.Codec.Command)
local Constants = require(script.Parent.Parent.Parent.Constants)
local Fields = require(script.Parent.Parent.Parent.Codec.Fields)
local State = require(script.Parent.Parent.Parent.Step.State)
local Types = require(script.Parent.Parent.Config.Types.Interpolate)

local RING: number = 8 -- The records each remote slot's ring keeps, the newest overwriting the oldest
local TICK_BYTES: number = 8 -- Each ring sample's relay tick, an f64 since it is unwrapped past the u16

-- A slot's look entry parts, the look then the held item, each at most its declarations' bound
local LOOK_REGION: number = 0
local HELD_REGION: number = Constants.MAX_LOOK
local PART_BYTES: number = Constants.MAX_LOOK + Constants.MAX_HELD

type DressCallback = Types.DressCallback
type FootstepCallback = Types.FootstepCallback
type HideCallback = Types.HideCallback
type HoldCallback = Types.HoldCallback
type Kind = Block.Kind
type Layout = Fields.Layout
type Limits = Command.Limits
type RevealCallback = Types.RevealCallback
type World = State.World

local Store = {
	RING = RING,
	TICK_BYTES = TICK_BYTES,
	LOOK_REGION = LOOK_REGION,
	HELD_REGION = HELD_REGION,
	PART_BYTES = PART_BYTES,

	-- What start was given
	delayBase = 0,
	delayMax = 0,
	rate = 0, -- Relay ticks a second
	simulationRate = 0, -- Simulation ticks a second, which the world's clock and gravity changes count
	lookLimits = { lean = 0, headCone = 0 } :: Limits, -- The lean and head cone a record's last byte steps to
	declared = nil :: Layout?, -- The game's compiled declarations, which a look entry's parts unpack against
	clientWorld = nil :: World?, -- The client's own world, whose gravity by tick every fall is drawn under
	started = false,

	-- The render clock: the render time and the newest tick both count relay ticks, unwrapped from the first block's
	clock = 0, -- Seconds the frames have advanced
	receiving = false, -- Whether a block has arrived
	newest = 0, -- The newest block's relay tick
	newestAt = 0, -- The clock when it arrived
	delay = 0, -- Seconds the render time aims to run behind the newest tick
	renderTime = 0,
	since = nil :: number?, -- The tick the newest spectate start or end began its view at, older blocks dropped

	-- What each Move acknowledges
	acking = false, -- Whether a block has set it since start or the newest spectate start or end
	acknowledged = 0, -- The newest relay sequence received, 0 for none
	mask = 0, -- The 16 sequences before it, bit 0 for the one just before

	-- The slot table, as its entries announce each slot
	generations = {} :: { [number]: number },
	taken = {} :: { [number]: boolean }, -- False for a freed slot or a life a death ended
	players = {} :: { [number]: Instance }, -- A live player's slot's Player

	-- Each slot's stretch of being sent to this viewer, and its life's newest reveal or hide
	kinds = {} :: { [number]: Kind }, -- An open stretch's kind
	changed = {} :: { [number]: number }, -- The tick of the newest reveal or hide this life applied
	hides = {} :: { [number]: number }, -- A hide's tick, which closes the stretch once the render time passes it
	culled = {} :: { [number]: boolean }, -- Whether anti-ESP made a waiting hide, as the newest copy of it says
	frozen = {} :: { [number]: true }, -- The closed stretches a hide anti-ESP made left a player's frozen body for
	hiding = {} :: { number }, -- The slots that may have a hide waiting
	withheld = {} :: { [number]: number }, -- A withheld stretch's newest withheld record's tick, while it is withheld

	-- Each sleeper's place, from the records of its stretch, and the fall its newest move draws, by slot
	places = {} :: { [number]: vector }, -- Where its newest record lies
	placeYaws = {} :: { [number]: number }, -- Radians
	fallTicks = {} :: { [number]: number }, -- The tick its fall starts at, nil while it never moved
	fallFrom = {} :: { [number]: vector },
	fallFromYaws = {} :: { [number]: number },
	fallTo = {} :: { [number]: vector },
	fallToYaws = {} :: { [number]: number },

	-- Each slot's ring, by slot in buffers: the samples' ticks and records, the newest's place and how many it holds
	ringTicks = buffer.create(0),
	ringRecords = buffer.create(0),
	ringHeads = buffer.create(0),
	ringCounts = buffer.create(0),

	-- Each slot's look entry parts as last applied: their bytes in parts, lengths and blocks' ticks
	parts = buffer.create(0),
	lookLengths = {} :: { [number]: number },
	heldLengths = {} :: { [number]: number }, -- 0 while the slot holds nothing
	lookTicks = {} :: { [number]: number },
	heldTicks = {} :: { [number]: number },

	-- What waits for the slot table to announce its generation, the newest of each by slot
	holdGenerations = {} :: { [number]: number },
	holdKinds = {} :: { [number]: Kind }, -- A reveal
	holdVisibilityTicks = {} :: { [number]: number }, -- A tick without a kind marks a hide
	holdRecordTicks = {} :: { [number]: number }, -- A record, its bytes in holdRecords
	holdLookTicks = {} :: { [number]: number }, -- Look entry parts, their bytes in holdParts
	holdHeldTicks = {} :: { [number]: number }, -- The held item can arrive independently of the outfit
	holdLookLengths = {} :: { [number]: number },
	holdHeldLengths = {} :: { [number]: number },
	holdRecords = buffer.create(0),
	holdParts = buffer.create(0),

	rebuilt = buffer.create(0), -- One block's changes rebuilt as whole records
	read = Block.new(), -- What each block is read into, so a block makes no table

	-- The callbacks of each signal, by the token their disconnect closure clears
	revealListeners = {} :: { [{ nil }]: RevealCallback },
	hideListeners = {} :: { [{ nil }]: HideCallback },
	dressListeners = {} :: { [{ nil }]: DressCallback },
	holdListeners = {} :: { [{ nil }]: HoldCallback },
	footstepListeners = {} :: { [{ nil }]: FootstepCallback },
}

return Store
