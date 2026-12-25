--[[
    The ports a relay worker's turns call out through, each writing into the
    result or answering from the hand-ins, and one viewer's turn, which sets
    what they answer with for that viewer
--]]

--!strict
--!native
local Block = require(script.Parent.Parent.Parent.Parent.Codec.Block)
local Constants = require(script.Parent.Parent.Parent.Parent.Constants)
local Store = require(script.Parent.Store)
local Turn = require(script.Parent.Parent.Turn)
local Types = require(script.Parent.Parent.Config.Types.Remote)
local Wire = require(script.Parent.Parent.Wire)

local MAX_WATCHERS: number = Constants.MAX_WATCHERS
local BITS: number = 8 -- A byte's, each one slot's answer in a viewer's row
local ROW_BYTES: number = Wire.ROW_BYTES -- A viewer's visible row, its quiet row right behind it

-- Anti-ESP's kinds as AntiEsp.answers gives them, which its stand-in reads
local FREE: number = 0
local PLAYER: number = 1
local NPC: number = 3

type Hand = Wire.Hand
type Key = Types.Key
type View = Turn.View
type Viewer = Turn.Viewer

-- Anti-ESP's kind and team by slot for this run's bodies, which the shared hand-in's header holds
local AntiKinds: buffer = Store.header.kinds
local AntiTeams: buffer = Store.header.teams

local Places: buffer = Store.places -- u16 by slot: its place from 1 in this run's walk
local Observed: { [Key]: boolean } = Store.observed -- The handles whose blocks a sink observes
local Observing: boolean = false

local Ids: { [Key]: number } = Store.ids
local Hands: { Hand } = Store.hands
local List: { Viewer } = Store.list

local Writer: Wire.Writer = Store.writer
local Own: buffer = buffer.create(0) -- This run's own hand-in, whose rows the stand-in for anti-ESP reads
local Recipients: { number } = {} -- The ids of the turn's recipients

-- The turn being taken: its viewer's visible row in Own, its quiet row behind it, its own team, its traffic, and
-- whether a sink observes any of its recipients
local TurnRow: number = 0
local TurnTeam: number = 0
local TurnTraffic: number = 0
local TurnObserved: boolean = false

local Ports = {}

-- A block the turn sends its recipients, into the result
function Ports.send(_: { Key }, data: buffer)
	Wire.send(Writer, data)
end

-- A block the turn sends its watchers alone, into the result
function Ports.sendWithheld(_: { Key }, data: buffer)
	Wire.withheld(Writer, data)
end

-- The sequence the turn's last block recorded for its recipients, into the result
function Ports.heard(_: { Key }, _: number, sequence: number)
	Wire.heard(Writer, sequence)
end

-- The viewer's traffic, as the hand-in gives it for the turn being taken
function Ports.traffic(_: Key): number
	return TurnTraffic
end

--[[
    Anti-ESP's stand-in, from the answers the front exported for this run:
    a free slot and an NPC visible, a player carrying the team of the
    viewer's own slot visible, a slot whose bit is set visible, and any
    other hidden. Each ask is kept at its walk place for the front's replay,
    as a mark where its quiet bit is set, the first three always as asks
--]]

function Ports.isHidden(_: Viewer, slot: number): boolean
	local place: number = buffer.readu16(Places, slot * 2)
	local kind: number = buffer.readu8(AntiKinds, slot)

	-- The quiet bit ignores teams, and a teammate's ask can make its viewer's record, so it goes as an ask
	if kind == FREE or kind == NPC or (kind == PLAYER and buffer.readf64(AntiTeams, slot * 8) == TurnTeam) then
		Wire.ask(Writer, place)

		return false
	end

	local at: number = TurnRow + slot // BITS
	local bit: number = bit32.lshift(1, slot % BITS)
	if bit32.btest(buffer.readu8(Own, at + ROW_BYTES), bit) then
		Wire.mark(Writer, place)
	else
		Wire.ask(Writer, place)
	end

	return not bit32.btest(buffer.readu8(Own, at), bit)
end

-- Whether a sink observes anything, as this run's shared hand-in says
function Ports.observing(): boolean
	return Observing
end

-- Whether a sink observes any of the first count keys
function Ports.observes(keys: { Key }, count: number): boolean
	for index: number = 1, count do
		if Observed[keys[index]] then
			return true
		end
	end

	return false
end

-- A tap on a block whose recipients no sink observes is the plain block just sent, so only an observed one carries
-- the bytes it was handed
function Ports.relayed(_: { Key }, _: number, block: Block.Block, data: buffer)
	if TurnObserved then
		Wire.relayed(Writer, block, data)
	else
		Wire.relayed(Writer, block, nil)
	end
end

-- The turn's tap on the withheld block just sent, by its records
function Ports.tapWithheld(_: Key, block: Block.Block, _: buffer)
	Wire.withheldTap(Writer, block)
end

-- Takes this run's own hand-in, whose rows isHidden reads
function Ports.setOwn(own: buffer)
	Own = own
end

-- Takes whether a sink observes anything this run, which the observing port answers
function Ports.setObserving(observing: boolean)
	Observing = observing
end

--[[
    One viewer's turn, the place from 1 in the list given: its recipients
    as its view's watchers stand, which open its section of the result,
    and the hand-in's answers, team and traffic for it
--]]

function Ports.take(index: number)
	local viewer: Viewer = List[index]
	local hand: Hand = Hands[index]
	local key: Key = viewer.key
	local view: View? = Turn.view(key)
	if not view then
		error(`A relay worker's viewer {hand.id} has no view after Turn.ready`)
	end

	Recipients[1] = hand.id
	local count: number = 1
	local observed: boolean = Observed[key] == true

	if view.watcherCount > 0 then
		for bit: number = 1, MAX_WATCHERS do
			local watcher: Key? = view.watchers[bit]
			if watcher ~= nil then
				local id: number? = Ids[watcher]
				if id == nil then
					error(`A relay worker's watcher at bit {bit} of viewer {hand.id} has no id`)
				end

				count += 1
				Recipients[count] = id
				if Observed[watcher] then
					observed = true
				end
			end
		end
	end

	TurnRow = hand.row
	TurnTeam = hand.team
	TurnTraffic = hand.traffic
	TurnObserved = observed
	Wire.turn(Writer, index, Recipients, count)

	local back: number? = nil
	if hand.back then
		back = hand.sequence
	end

	Turn.turn(viewer, back, hand.missed)
end

return Ports
