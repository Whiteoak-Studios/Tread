--[[
    The tables and buffers a relay worker's Remote files share, each made once
    as the worker loads and never replaced, so each file binds what it reads
--]]

--!strict
--!native
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Turn = require(script.Parent.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Remote)
local Wire = require(script.Parent.Parent.Wire)

local SLOTS: number = Constants.SLOTS

type Hand = Wire.Hand
type Key = Types.Key
type Shared = Wire.Shared
type Viewer = Turn.Viewer

-- The shared hand-in's header, bands and marks, with anti-ESP's kind and team by slot for this run's bodies
local Header: Shared = {
	run = 0,
	tick = 0,
	elapsed = 0,
	wire = 0,
	tune = Wire.tuning(),
	places = 0,
	looks = {},
	lookCount = 0,
	helds = {},
	heldCount = 0,
	observing = false,
	observed = {},
	observedCount = 0,
	kinds = buffer.create(SLOTS),
	teams = buffer.create(SLOTS * 8),
}

local Store = {
	ids = {} :: { [Key]: number }, -- Each handle's id, by the handle Turn keeps the id's view under
	header = Header,
	places = buffer.create(SLOTS * 2), -- u16 by slot: its place from 1 in this run's walk
	observed = {} :: { [Key]: boolean }, -- The handles whose blocks a sink observes

	-- The viewers handed in, each hand and viewer table kept for its place in the list and reused run to run
	hands = {} :: { Hand },
	list = {} :: { Viewer },

	writer = Wire.writer(), -- The result's writer, its buffer kept and grown across runs
}

return Store
